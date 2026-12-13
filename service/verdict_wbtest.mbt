///|
/// A P-256 key made for one test, standing in for a passkey: it enrolls and
/// signs as a browser's WebAuthn ceremony would, over loopback's origin.
priv struct Passkey {
  dir : String
  credential : String
}

///|
async fn openssl(args : Array[String]) -> Unit {
  let ran = @process.run(
    "/usr/bin/openssl",
    args,
    stdout=Collect,
    stderr=Collect,
  )
  guard ran.exit_code == 0 else { fail(ran.stderr_text()) }
}

///|
async fn Passkey::new(dir : String, credential : String) -> Passkey {
  let dir = dir + "/" + credential
  @fs.mkdir(dir)
  openssl([
    "ecparam",
    "-name",
    "prime256v1",
    "-genkey",
    "-noout",
    "-out",
    dir + "/key.pem",
  ])
  openssl([
    "ec",
    "-in",
    dir + "/key.pem",
    "-pubout",
    "-outform",
    "DER",
    "-out",
    dir + "/public.der",
  ])
  { dir, credential, }
}

///|
/// The authenticator data of a present, verified user of localhost.
fn authenticator(flags~ : Byte = b'\x05') -> Bytes {
  Bytes::from_array(
    [
      ..@crypto.sha256(@utf8.encode("localhost")).iter().collect(),
      flags,
      b'\x00',
      b'\x00',
      b'\x00',
      b'\x00',
    ],
  )
}

///|
/// The client data of a ceremony of `kind` over `statement`.
fn client(
  kind : String,
  statement : String,
  origin~ : String = "http://localhost:47127",
) -> Bytes {
  let json : Json = {
    "type": kind,
    "challenge": challenge(statement),
    "origin": origin,
  }
  @utf8.encode(json.stringify())
}

///|
async fn Passkey::enrollment(self : Passkey, db : String) -> Json {
  guard owner_state(db) is Object(state) &&
    state.get("statement") is Some(String(statement)) else {
    fail("no enrollment statement")
  }
  {
    "credential": self.credential,
    "key": @base64.encode(@fs.read_binary(self.dir + "/public.der")),
    "client": @base64.encode(client("webauthn.create", statement)),
    "authenticator": @base64.encode(authenticator()),
  }
}

///|
/// The body a browser posts to record `statement` as a verdict.
async fn Passkey::sign(
  self : Passkey,
  statement : String,
  flags~ : Byte = b'\x05',
) -> Json {
  let data = authenticator(flags~)
  let body = client("webauthn.get", statement)
  @fs.write_binary(
    self.dir + "/message",
    Bytes::from_array(
      [..data.to_array(), ..@crypto.sha256(body).iter().collect()],
    ),
  )
  openssl([
    "dgst",
    "-sha256",
    "-sign",
    self.dir + "/key.pem",
    "-out",
    self.dir + "/signature",
    self.dir + "/message",
  ])
  {
    "statement": statement,
    "credential": self.credential,
    "authenticator": @base64.encode(data),
    "client": @base64.encode(body),
    "signature": @base64.encode(@fs.read_binary(self.dir + "/signature")),
  }
}

///|
fn png(red : Byte) -> Bytes {
  // A 1×1 RGB PNG whose only pixel's red is `red`; its CRCs are not checked
  // by the decoder ingest runs, so only the bytes, and the digest, differ.
  let base = @base64.decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgiPgPAAGzAVj4UtvuAAAAAElFTkSuQmCC",
  ) catch {
    _ => panic()
  }
  if red == b'\x00' {
    base
  } else {
    @base64.decode(
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMIiPgPAAKjAaisxwbQAAAAAElFTkSuQmCC",
    ) catch {
      _ => panic()
    }
  }
}

///|
/// Ingests `bytes` as `screen` of Sky, in `variant`.
async fn shot(
  db : String,
  dir : String,
  bytes : Bytes,
  variant~ : String = "",
) -> Json {
  @fs.write_binary(dir + "/shot.png", bytes)
  guard handle(
      Ingest(
        project="Sky",
        shots=["Home=" + dir + "/shot.png"],
        dry_run=false,
        scenario="moonlight.conformance",
        variant~,
      ),
      db~,
    )
    is Receipt(body~) &&
    @json.parse(body) is Object(o) &&
    o.get("versions") is Some(Array([version])) else {
    fail("ingest failed")
  }
  version
}

///|
fn text(answer : @core.Answer) -> String {
  ToJson::to_json(answer).stringify()
}

///|
/// The statement `propose` answers for `json`.
async fn statement(db : String, json : Json) -> String {
  guard propose(db, json) is Receipt(body~) &&
    @json.parse(body) is Object(o) &&
    o.get("statement") is Some(String(statement)) else {
    fail("no statement for \{json.stringify()}")
  }
  statement
}

///|
/// Each verdict as `verdicts` lists it: (decision, verified, current, reason).
async fn listed(db : String) -> Array[(String, Bool, Bool, String)] {
  guard verdicts(db) is Receipt(body~) &&
    @json.parse(body) is Object(o) &&
    o.get("verdicts") is Some(Array(rows)) else {
    fail("no verdicts")
  }
  rows.map(row => {
    guard row is Object(r) &&
      r.get("decision") is Some(String(decision)) &&
      r.get("verified") is Some(True | False as verified) &&
      r.get("current") is Some(True | False as current) &&
      r.get("reason") is Some(String(reason)) else {
      panic()
    }
    (decision, verified is True, current is True, reason)
  })
}

///|
async fn with_dir(body : async (String, String) -> Unit) -> Unit {
  let dir = @fs.realpath(@fs.tmpdir(prefix="moonlight-verdict-test-"))
  defer @fs.remove(dir, recursive=true)
  body(dir, dir + "/review.db")
}

///|
async test "only the enrolled owner's passkey records a verdict and a forged or edited one never verifies" {
  with_dir((dir, db) => {
    let version = shot(db, dir, png(b'\x00'))
    assert_true(
      text(propose(db, { "decision": "approve", "version": 1 })).contains(
        "请先登记主人",
      ),
    )
    let owner = Passkey::new(dir, "owner")
    let agent = Passkey::new(dir, "agent")
    assert_eq(text(enroll(db, owner.enrollment(db))), "{\"changed\":true}")
    // The first enrollment holds: an agent's key cannot replace the owner's.
    assert_true(
      text(enroll(db, agent.enrollment(db))).contains("主人已登记"),
    )
    let approve = statement(db, { "decision": "approve", "version": 1 })
    // Signed by another key under the owner's credential, or without
    // verification of the user, it is refused.
    let forged = agent.sign(approve)
    if forged is Object(o) {
      o["credential"] = "owner"
    }
    assert_true(text(decide(db, forged)).contains("签名无效"))
    assert_true(text(decide(db, agent.sign(approve))).contains("不是主人"))
    assert_true(
      text(decide(db, owner.sign(approve, flags=b'\x01'))).contains("验证"),
    )
    assert_eq(text(decide(db, owner.sign(approve))), "{\"changed\":true}")
    assert_eq(listed(db), [("approve", true, true, "")])
    // A row an agent writes into the store itself verifies as nothing.
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE verdicts SET statement=replace(statement,'approve','reopen')",
        [],
      )
    })
    |> ignore
    store.close()
    assert_eq(listed(db), [("reopen", false, true, "")])
    ignore(version)
  })
}

///|
async test "a new version reopens its visual approval while an equal image or another variant keeps it" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enroll(db, owner.enrollment(db)))
    ignore(shot(db, dir, png(b'\x00'), variant="en"))
    let approve = statement(db, { "decision": "approve", "version": 1 })
    assert_eq(text(decide(db, owner.sign(approve))), "{\"changed\":true}")
    // The same bytes in the same variant reuse the version; in another
    // variant they are a version of a subject of their own.
    guard shot(db, dir, png(b'\x00'), variant="en") is Object(same) else {
      fail("no version")
    }
    assert_eq(same.get("id"), Some(1))
    guard shot(db, dir, png(b'\x00'), variant="zh-Hans") is Object(other) else {
      fail("no version")
    }
    assert_eq(other.get("id"), Some(2))
    assert_eq(listed(db), [("approve", true, true, "")])
    // New bytes for the approved variant reopen its approval, and only it.
    ignore(shot(db, dir, png(b'\x01'), variant="en"))
    assert_eq(listed(db), [
      ("approve", true, false, "新版本 r2 取代了认可的 r1"),
    ])
    // The statement signed before the new version is stale now.
    let late = owner.sign(approve)
    assert_true(text(decide(db, late)).contains("已过时"))
    let again = statement(db, { "decision": "approve", "version": 3 })
    assert_eq(text(decide(db, owner.sign(again))), "{\"changed\":true}")
    // Replaying the first signature after a later verdict is refused too.
    ignore(shot(db, dir, png(b'\x00'), variant="en"))
    let reopen = statement(db, { "decision": "reopen", "version": 4 })
    assert_eq(text(decide(db, owner.sign(reopen))), "{\"changed\":true}")
    assert_true(text(decide(db, owner.sign(reopen))).contains("已过时"))
  })
}

///|
/// A project whose source repository holds one trot-cli flow: its steps in
/// `flow.json`, its actions and expected outcome in the script.
async fn ledger(dir : String, db : String) -> String {
  let root = dir + "/repo"
  @fs.mkdir(root + "/qa/flows/save", recursive=true)
  @fs.write_text(
    root + "/qa/flows/save/flow.json",
    (
      #|{"kind": "trot-cli.flow", "version": 1, "name": "save", "title": "Save a draft",
      #| "description": "Edit and save", "engine": "scene", "script": "e2e/save.spec.ts",
      #| "steps": [{"name": "Edit", "description": "Type", "screen": "editor", "state": "draft"},
      #|           {"name": "Save", "description": "Saved", "screen": "editor", "state": "saved"}]}
    ),
  )
  @fs.mkdir(root + "/e2e")
  @fs.write_text(
    root + "/e2e/save.spec.ts",
    "await $('~save').click(); await expect($('~status')).toHaveText('Saved')\n",
  )
  let store = @db.open(db, migrations=@core.migrations)
  store.write(dry_run=false, tx => {
    tx.execute("INSERT OR REPLACE INTO sources(project,root) VALUES('Sky',?)", [
      Text(root),
    ])
  })
  |> ignore
  store.close()
  root
}

///|
async test "an equal image with a changed route or outcome reopens only the flow approval" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enroll(db, owner.enrollment(db)))
    ignore(shot(db, dir, png(b'\x00')))
    let root = ledger(dir, db)
    guard flows(db) is Object(listing) &&
      listing.get("flows") is Some(Array([Object(save)])) &&
      save.get("steps") is Some(Array(steps)) else {
      fail("no flows")
    }
    assert_eq(save.get("title"), Some("Save a draft"))
    assert_eq(steps.length(), 2)
    let flow : Json = {
      "decision": "approve",
      "project": "Sky",
      "flow": "save",
    }
    let visual : Json = { "decision": "approve", "version": 1 }
    assert_eq(
      text(decide(db, owner.sign(statement(db, visual)))),
      "{\"changed\":true}",
    )
    assert_eq(
      text(decide(db, owner.sign(statement(db, flow)))),
      "{\"changed\":true}",
    )
    // An unrelated path and the flow's own labels keep both verdicts.
    @fs.write_text(root + "/README.md", "unrelated\n")
    let definition = root + "/qa/flows/save/flow.json"
    let original = @fs.read_text(definition)
    @fs.write_text(
      definition,
      original.replace(old="Save a draft", new="Keep a draft"),
    )
    assert_eq(listed(db), [
      ("approve", true, true, ""),
      ("approve", true, true, ""),
    ])
    // Save now discards: the screen renders the same bytes, so the visual
    // approval stands, and the flow's changed outcome reopens it.
    ignore(shot(db, dir, png(b'\x00')))
    let script = root + "/e2e/save.spec.ts"
    @fs.write_text(
      script, "await $('~save').click(); await expect($('~status')).toHaveText('Discarded')\n",
    )
    assert_eq(listed(db), [
      ("approve", true, true, ""),
      ("approve", true, false, "动作或预期结果变了"),
    ])
    // A changed route reopens it too, with its own reason.
    @fs.write_text(
      definition,
      original.replace(old="\"saved\"", new="\"closed\""),
    )
    assert_eq(
      listed(db)[1].3,
      "路线或中间状态变了，动作或预期结果变了",
    )
    assert_true(
      text(
        propose(db, { "decision": "approve", "project": "Sky", "flow": "../x" }),
      ).contains("trot-cli"),
    )
  })
}

///|
async test "an agent's proposal is kept as a request and records no verdict" {
  with_dir((dir, db) => {
    ignore(shot(db, dir, png(b'\x00')))
    assert_eq(
      text(request(db, { "version": 1, "note": "ready for review" })),
      "{\"changed\":true}",
    )
    assert_true(
      text(request(db, { "version": 9 })).contains("没有这个版本"),
    )
    guard verdicts(db) is Receipt(body~) && @json.parse(body) is Object(o) else {
      fail("no verdicts")
    }
    assert_eq(o.get("verdicts"), Some([]))
    guard o.get("requests") is Some(Array([Object(asked)])) else { fail(body) }
    assert_eq(asked.get("note"), Some("ready for review"))
  })
}

///|
async test "migrating keeps history with legacy approvals and receipts while an older binary never writes the result" {
  with_dir((dir, db) => {
    // A store as the previous release left it: a reviewed, delivered note.
    let old = @core.migrations[:4].to_owned()
    let store = @db.open(db, migrations=old)
    store.write(dry_run=false, tx => {
      tx.execute("INSERT INTO images VALUES('d',x'00')", [])
      tx.execute("INSERT INTO submissions(id,project) VALUES(1,'Sky')", [])
      tx.execute(
        "INSERT INTO versions(id,submission,screen,revision,digest,approved) VALUES(1,1,'Home',1,'d',1)",
        [],
      )
      tx.execute(
        "INSERT INTO annotations(id,version,x,y,body,token) VALUES(1,1,0.5,0.5,'move','t')",
        [],
      )
      tx.execute(
        "INSERT INTO deliveries(annotation,checkout,issue,action) VALUES(1,'sky',7,'filed')",
        [],
      )
    })
    |> ignore
    // What the previous release holds, read as its schema has it.
    let legacy = store.read(tx => {
      tx
      .query(
        "SELECT revision,digest,approved,(SELECT count(*) FROM annotations) FROM versions",
        [],
      )
      .map(row => (row.int(0), row.text(1), row.int(2) == 1, row.int(3)))
    })
    store.close()
    assert_eq(legacy, [(1, "d", true, 1)])
    guard handle(Feedback, db~) is Receipt(body~) else { fail("no library") }
    guard @json.parse(body) is Object(after) &&
      after.get("versions") is Some(Array([Object(version)])) &&
      version.get("revision") is Some(Number(revision, ..)) &&
      version.get("digest") is Some(String(digest)) &&
      version.get("annotations") is Some(Array(annotations)) else {
      fail(body)
    }
    assert_eq(
      [
        (
          revision.to_int(),
          digest,
          version.get("approved") == Some(true),
          annotations.length(),
        ),
      ],
      legacy,
    )
    assert_eq(listed(db), [])
    // The previous release refuses the migrated store and writes nothing.
    let refused = try {
      @db.open(db, migrations=old).close()
      "opened"
    } catch {
      @db.Newer(version~, known~) => "\{version} > \{known}"
      _ => "refused otherwise"
    }
    assert_eq(refused, "5 > 4")
    // A failed step rolls back whole: the store stays as it was.
    let copy = dir + "/copy.db"
    let fresh = @db.open(copy, migrations=old)
    fresh.close()
    let broken = [
      ..old, "ALTER TABLE versions ADD COLUMN x; SELECT nope FROM nowhere;",
    ]
    assert_true(
      try {
        @db.open(copy, migrations=broken).close()
        false
      } catch {
        _ => true
      },
    )
    @db.open(copy, migrations=old).close()
  })
}

///|
async test "only the owner's passkey signs in for live control" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    let agent = Passkey::new(dir, "agent")
    let statement = sign_in_statement("n1")
    assert_false(attests(db, statement, owner.sign(statement)))
    ignore(enroll(db, owner.enrollment(db)))
    assert_true(attests(db, statement, owner.sign(statement)))
    assert_false(attests(db, sign_in_statement("n2"), owner.sign(statement)))
    assert_false(attests(db, statement, agent.sign(statement)))
  })
}

///|
/// A field of `json`'s object `key`, base64-decoded.
fn bytes_of(json : Json, key : String) -> Bytes {
  guard json is Object(o) && o.get(key) is Some(String(text)) else { panic() }
  decode(text) catch {
    _ => panic()
  }
}

///|
async test "verdicts answers the owner's public key, whose SHA-256 is its fingerprint and which openssl checks a verdict's signature with" {
  with_dir((dir, db) => {
    ignore(shot(db, dir, png(b'\x00')))
    let owner = Passkey::new(dir, "owner")
    assert_eq(text(enroll(db, owner.enrollment(db))), "{\"changed\":true}")
    let approve = statement(db, { "decision": "approve", "version": 1 })
    assert_eq(text(decide(db, owner.sign(approve))), "{\"changed\":true}")
    guard verdicts(db) is Receipt(body~) &&
      @json.parse(body) is Object(answer) &&
      answer.get("owner") is Some(Object(_) as enrolled) &&
      enrolled is Object(fields) &&
      fields.get("key") is Some(String(fingerprint)) &&
      answer.get("verdicts") is Some(Array([Object(verdict)])) &&
      verdict.get("evidence") is Some(evidence) else {
      fail("no owner or verdict")
    }
    let key = bytes_of(enrolled, "public_key")
    assert_eq(hex(@crypto.sha256(key)), fingerprint)
    assert_eq(key, @fs.read_binary(owner.dir + "/public.der"))
    // A consumer holds only the pinned key and what `verdicts` answers.
    let pinned = dir + "/pinned"
    @fs.mkdir(pinned)
    @fs.write_binary(pinned + "/key.der", key)
    @fs.write_binary(pinned + "/sig", bytes_of(evidence, "signature"))
    @fs.write_binary(
      pinned + "/msg",
      Bytes::from_array(
        [
          ..bytes_of(evidence, "authenticator").to_array(),
          ..@crypto.sha256(bytes_of(evidence, "client")).iter().collect(),
        ],
      ),
    )
    openssl([
      "dgst",
      "-sha256",
      "-verify",
      pinned + "/key.der",
      "-keyform",
      "DER",
      "-signature",
      pinned + "/sig",
      pinned + "/msg",
    ])
    // The same check refuses a message the owner did not sign.
    @fs.write_binary(pinned + "/msg", b"not the owner's")
    let refused = @process.run(
      "/usr/bin/openssl",
      [
        "dgst",
        "-sha256",
        "-verify",
        pinned + "/key.der",
        "-keyform",
        "DER",
        "-signature",
        pinned + "/sig",
        pinned + "/msg",
      ],
      stdout=Collect,
      stderr=Collect,
    )
    assert_true(refused.exit_code != 0)
  })
}
