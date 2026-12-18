///|
/// Keeps the owner's decision on `json` pending, as the ✓ does.
async fn pended(db : String, json : Json) -> String {
  text(handle(Pend(choice=json.stringify()), db~))
}

///|
/// The pending decisions, as `GET /pending` answers them.
async fn waiting(db : String) -> Array[Json] {
  guard received(db, Pending) is Object(o) &&
    o.get("pending") is Some(Array(rows)) else {
    fail("no pending")
  }
  rows
}

///|
/// The list a page shows and sends with the press: each `{"id", "sha256"}`.
fn shown(rows : Array[Json]) -> Json {
  Json::array(
    rows.map(row => {
      guard row is Object(o) else { panic() }
      ({ "id": o.get("id").unwrap(), "sha256": o.get("sha256").unwrap() } : Json)
    }),
  )
}

///|
/// The group `propose` answers for `members`, as a page asks it.
async fn grouped(db : String, members : Json) -> Map[String, Json] {
  guard proposed(db, { "members": members }) is Receipt(body~) &&
    @json.parse(body) is Object(o) else {
    fail("no group for \{members.stringify()}")
  }
  o
}

///|
/// The body a page posts once the passkey signed the group `asked`.
async fn Passkey::seal(self : Passkey, asked : Map[String, Json]) -> Json {
  guard asked.get("statement") is Some(String(group)) &&
    self.sign(group) is Object(body) else {
    fail("no group statement")
  }
  body["members"] = asked.get("members").unwrap()
  Json::object(body)
}

///|
/// Sky's Home in each of `variants`, as captured on an iPhone: versions 1, 2, ….
async fn screens(db : String, dir : String, variants : Array[String]) -> Unit {
  for variant in variants {
    ignore(shot(db, dir, png(b'\x00'), variant~))
  }
}

///|
fn approve(version : Int32) -> Json {
  { "decision": "approve", "version": version }
}

///|
/// Each stale entry as `name（reason）`.
fn named_stale(json : Json?) -> Array[String] {
  guard json is Some(Array(rows)) else { return [] }
  rows.map(row => {
    guard row is Object(o) &&
      o.get("name") is Some(String(name)) &&
      o.get("reason") is Some(String(reason)) else {
      panic()
    }
    "\{name}（\{reason}）"
  })
}

///|
async test "decisions made one by one wait unsigned, and one press over their group records each as verified" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    let variants = Array::makei(45, i => "v\{i}")
    screens(db, dir, variants)
    for i in 1..<=45 {
      assert_eq(pended(db, approve(i)), "{\"changed\":true}")
    }
    let rows = waiting(db)
    assert_eq(rows.length(), 45)
    // Waiting is never a verdict, and shows as such where the subject does.
    assert_eq(listed(db), [])
    guard received(db, Library(project="Sky", version=0)) is Object(library) &&
      library.get("versions") is Some(Array([Object(first), ..])) else {
      fail("no library")
    }
    assert_eq(
      first.get("standing"),
      Some({ "state": "pending", "decision": "approve" }),
    )
    let asked = grouped(db, shown(rows))
    guard asked.get("members") is Some(Array(members)) else { fail("members") }
    assert_eq(members.length(), 45)
    assert_eq(named_stale(asked.get("stale")), [])
    // One assertion: its challenge is the group's SHA-256.
    guard asked.get("statement") is Some(String(group)) else { fail("group") }
    assert_eq(asked.get("challenge"), Some(Json::string(challenge(group))))
    let done = text(decided(db, owner.seal(asked)))
    assert_eq(done, "{\"changed\":true,\"signed\":45,\"stale\":[]}")
    let verdicts = listed(db)
    assert_eq(verdicts.length(), 45)
    assert_true(verdicts.iter().all(v => v.1 && v.2))
    assert_eq(waiting(db), [])
    // Each verdict carries the group its assertion signed.
    guard judged(db) is Receipt(body~) &&
      @json.parse(body) is Object(o) &&
      o.get("verdicts") is Some(Array([Object(v), ..])) &&
      v.get("evidence") is Some(Object(evidence)) else {
      fail("no evidence")
    }
    assert_eq(evidence.get("group"), Some(Json::string(group)))
  })
}

///|
async test "a subject changed after its ✓ is named stale and left out, and the rest are signed" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    screens(db, dir, ["en", "zh", "fr"])
    for i in 1..<=3 {
      ignore(pended(db, approve(i)))
    }
    let rows = waiting(db)
    // A new version of `en` after its ✓, before the press.
    ignore(shot(db, dir, png(b'\x01'), variant="en"))
    guard waiting(db) is [Object(en), ..] else { fail("no pending") }
    assert_eq(
      en.get("stale"),
      Some(Json::string("新版本 r2 取代了认可的 r1")),
    )
    let asked = grouped(db, shown(rows))
    assert_eq(named_stale(asked.get("stale")), [
      "Sky · Home · moonlight.conformance · en · iOS · iPhone（新版本 r2 取代了认可的 r1）",
    ])
    guard asked.get("members") is Some(Array(members)) else { fail("members") }
    assert_eq(members.length(), 2)
    // `zh` changes between the proposal and the press: it is named too.
    ignore(shot(db, dir, png(b'\x01'), variant="zh"))
    let done = text(decided(db, owner.seal(asked)))
    assert_true(done.contains("\"signed\":1"), msg=done)
    assert_true(done.contains("· zh · iOS · iPhone"), msg=done)
    assert_eq(listed(db).map(v => v.1), [true])
    // The stale decisions still wait, shown stale, until taken out.
    assert_eq(waiting(db).length(), 2)
    guard waiting(db) is [Object(first), ..] &&
      first.get("id") is Some(Number(id, ..)) else {
      fail("no pending")
    }
    let id = id.to_int()
    assert_eq(text(handle(Unpend(id~), db~)), "{\"changed\":true}")
    assert_eq(waiting(db).length(), 1)
    // Taken out, it is not there to take out again, and a page that still
    // shows it is told it was taken out.
    let again = text(handle(Unpend(id~), db~))
    assert_true(
      again.contains("没有这个待签的决定：\{id}"),
      msg=again,
    )
    let old = text(proposed(db, { "members": shown(rows) }))
    assert_true(old.contains("待签 #\{id}（已取出）"), msg=old)
    // A group of only stale decisions has nothing to sign, nor has none.
    assert_true(
      text(proposed(db, { "members": shown(waiting(db)) })).contains(
        "没有可签名的决定",
      ),
    )
    let none = text(proposed(db, { "members": [] }))
    assert_true(none.contains("没有要签名的决定"), msg=none)
  })
}

///|
async test "only what the page showed is signed: an item added or changed behind it is not" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    screens(db, dir, ["en", "zh"])
    ignore(pended(db, approve(1)))
    let rows = waiting(db)
    // An agent writes a decision the owner never made, and rewrites the
    // one shown, after the page drew its list.
    ignore(pended(db, approve(2)))
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE pending SET statement=replace(statement,'approve','reopen') WHERE id=1",
        [],
      )
    })
    |> ignore
    store.close()
    // Both are in plain view on the list a page reads now.
    assert_eq(waiting(db).length(), 2)
    let refused = text(proposed(db, { "members": shown(rows) }))
    assert_true(refused.contains("显示后被改动"), msg=refused)
    // The list shown now signs both: the owner saw them.
    let asked = grouped(db, shown(waiting(db)))
    guard asked.get("members") is Some(Array(members)) else { fail("members") }
    assert_eq(members.length(), 2)
  })
}

///|
async test "a group forged, edited or naming a member it does not list records nothing" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    let agent = Passkey::new(dir, "agent")
    ignore(enrolled(db, owner.enrollment(db)))
    screens(db, dir, ["en", "zh"])
    ignore(pended(db, approve(1)))
    let asked = grouped(db, shown(waiting(db)))
    // Another key under the owner's credential.
    guard agent.seal(asked) is Object(forged) else { panic() }
    forged["credential"] = "owner"
    assert_true(
      text(decided(db, Json::object(forged))).contains("签名无效"),
    )
    // The group edited after the press, to list one more.
    let other = statement(db, approve(2))
    guard owner.seal(asked) is Object(edited) &&
      edited.get("statement") is Some(String(group)) else {
      panic()
    }
    edited["statement"] = Json::string(
      group.replace(old="[", new="[\"\{digest(other)}\","),
    )
    edited["members"] = [Json::string(other)]
    assert_true(
      text(decided(db, Json::object(edited))).contains(
        "签名与认可内容不符",
      ),
    )
    // A statement the group does not list, beside its own.
    guard owner.seal(asked) is Object(added) &&
      added.get("members") is Some(Array(members)) else {
      panic()
    }
    added["members"] = Json::array([..members, Json::string(other)])
    assert_true(
      text(decided(db, Json::object(added))).contains(
        "不在所签的认可组里",
      ),
    )
    assert_eq(listed(db), [])
    // The group as signed records its member.
    assert_true(text(decided(db, owner.seal(asked))).contains("\"signed\":1"))
    assert_eq(listed(db), [("approve", true, true, "")])
  })
}

///|
async test "in the store, a member edited, added or replayed verifies as nothing and the others stand" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    screens(db, dir, ["en", "zh", "fr", "de"])
    for i in 1..<=3 {
      ignore(pended(db, approve(i)))
    }
    ignore(decided(db, owner.seal(grouped(db, shown(waiting(db))))))
    assert_eq(listed(db).map(v => v.1), [true, true, true])
    let store = @db.open(db, migrations=@core.migrations)
    let edit = (sql : String) => {
      store.write(dry_run=false, tx => tx.execute(sql, [])) |> ignore
    }
    // Edited: the second member's statement now reopens.
    edit(
      "UPDATE verdicts SET statement=replace(statement,'approve','reopen') WHERE id=2",
    )
    // Added: a row for `de`, under the group and assertion of the first.
    edit(
      (
        #|INSERT INTO verdicts(subject,statement,credential,authenticator,client,signature,signed)
        #|SELECT replace(subject,'"en"','"de"'),replace(statement,'"en"','"de"'),credential,authenticator,client,signature,signed FROM verdicts WHERE id=1
      ),
    )
    // Replayed: the third member, again.
    edit(
      (
        #|INSERT INTO verdicts(subject,statement,credential,authenticator,client,signature,signed)
        #|SELECT subject,statement,credential,authenticator,client,signature,signed FROM verdicts WHERE id=3
      ),
    )
    store.close()
    assert_eq(listed(db).map(v => (v.0, v.1)), [
      ("approve", true),
      ("reopen", false),
      ("approve", true),
      ("approve", false),
      ("approve", false),
    ])
    // Removed: deleting the first leaves the third standing alone.
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute("DELETE FROM verdicts WHERE id IN (1,2)", [])
    })
    |> ignore
    store.close()
    assert_eq(listed(db).map(v => v.1), [true, false, false])
  })
}

///|
async test "a decision never signed is no verdict, and a sign-in's assertion records none" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    screens(db, dir, ["en"])
    ignore(pended(db, approve(1)))
    // An agent writes a verdict row from the pending statement, unsigned.
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO verdicts(subject,statement,credential,authenticator,client,signature) SELECT subject,statement,'owner',x'00',x'00',x'00' FROM pending",
        [],
      )
    })
    |> ignore
    store.close()
    assert_eq(listed(db), [("approve", false, true, "")])
    // The owner's sign-in signs a nonce: never a group or a verdict.
    let sign_in = owner.sign(sign_in_statement("n1"))
    if sign_in is Object(o) {
      o["members"] = [Json::string(statement(db, approve(1)))]
    }
    assert_true(text(decided(db, sign_in)).contains("认可内容无效"))
  })
}

///|
async test "a consumer checks one member of a group alone with openssl, as `verdicts --help` says" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    screens(db, dir, ["en", "zh"])
    for i in 1..<=2 {
      ignore(pended(db, approve(i)))
    }
    ignore(decided(db, owner.seal(grouped(db, shown(waiting(db))))))
    guard judged(db) is Receipt(body~) &&
      @json.parse(body) is Object(o) &&
      o.get("owner") is Some(Object(who)) &&
      who.get("public_key") is Some(String(key)) &&
      o.get("verdicts") is Some(Array([_, Object(v)])) &&
      v.get("evidence") is Some(Object(evidence)) else {
      fail("no verdicts")
    }
    let field = (name : String) => {
      guard evidence.get(name) is Some(String(value)) else { panic() }
      value
    }
    let check = dir + "/check"
    @fs.mkdir(check)
    @fs.write_text(check + "/key.b64", key)
    for name in ["signature", "authenticator", "client"] {
      @fs.write_text(check + "/" + name + ".b64", field(name))
    }
    @fs.write_text(check + "/statement", field("statement"))
    // The steps of the help, (1) and (4), in a shell.
    let ran = @process.run(
      "/bin/sh",
      [
        "-c",
        (
          #|set -e; cd "$1"
          #|base64 -d < key.b64 > key.der; base64 -d < signature.b64 > sig
          #|base64 -d < authenticator.b64 > auth; base64 -d < client.b64 > client
          #|cat auth > msg; openssl dgst -sha256 -binary client >> msg
          #|openssl dgst -sha256 -verify key.der -keyform DER -signature sig msg
          #|openssl dgst -sha256 -r < statement
        ),
        "sh",
        check,
      ],
      stdout=Collect,
      stderr=Collect,
    )
    let out = ran.stdout_text()
    assert_true(out.contains("Verified OK"), msg=out + ran.stderr_text())
    // The statement's SHA-256 is a member of the group, and the challenge
    // is the group's.
    let listed = out.split("\n").nth(1).unwrap().split(" ").next().unwrap()
    assert_true(group_members(field("group")).contains(listed.to_owned()))
    guard @json.parse(@utf8.decode(decode(field("client")))) is Object(c) else {
      fail("no client")
    }
    assert_eq(c.get("challenge"), Some(Json::string(challenge(field("group")))))
  })
}

///|
async test "a decision listed twice is signed once, and a newer version of its subject does not wait" {
  with_dir((dir, db) => {
    ignore(enrolled(db, Passkey::new(dir, "owner").enrollment(db)))
    screens(db, dir, ["en"])
    ignore(pended(db, approve(1)))
    guard shown(waiting(db)) is Array([item]) else { fail("no pending") }
    let asked = grouped(db, Json::array([item, item]))
    guard asked.get("members") is Some(Array(members)) else { fail("members") }
    assert_eq(members.length(), 1)
    // A new version of `en`: the decision covers r1 alone.
    ignore(shot(db, dir, png(b'\x01'), variant="en"))
    guard received(db, Library(project="Sky", version=0)) is Object(library) &&
      library.get("versions") is Some(Array(versions)) else {
      fail("no library")
    }
    let pending = versions.filter(v => {
      v is Object(o) &&
      o.get("standing") is Some(Object(s)) &&
      s.get("state") == Some(Json::string("pending"))
    })
    assert_eq(versions.length(), 2)
    assert_eq(pending.length(), 1)
  })
}
