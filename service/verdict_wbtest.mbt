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
  guard owner_of(db) is Object(state) &&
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
/// A capture of the profile, as a provider's Capture answers it: `bytes`
/// drawn at a 1×1 point scene, on the runtime `host` names
/// (`platform/deviceFamily/environment`), for the session's `target` ("" for
/// none), with the digest the provider gives, the PNG's own by default.
/// `accept` is the environments the session's target accepts, when it
/// lists them (ADR 0008).
fn profile_capture(
  bytes : Bytes,
  variant~ : String = "",
  target~ : String = "ios/iphone",
  accept? : Array[String],
  host~ : String = "ios/iphone/device",
  digest? : String,
) -> Json {
  let runtime = match host.split("/").collect() {
    [p, f, e] =>
      {
        "platform": p.to_owned(),
        "deviceFamily": f.to_owned(),
        "environment": e.to_owned(),
        "osVersion": "26.2",
      }
    _ => panic()
  }
  let observation : Map[String, Json] = {
    "runtime": runtime,
    "textCategory": "large",
    "bounds": { "x": 0, "y": 0, "width": 1, "height": 1 },
    "scale": 1,
    "limitations": [],
  }
  if target != "" {
    let asked = @review.target_of_key(target)
    if accept is Some(environments) && asked is Object(t) {
      t["accept"] = Json::array(environments.map(e => Json::string(e)))
    }
    observation["target"] = asked
  }
  {
    "state": {
      "provider": "tide-xcode",
      "session": "s1",
      "scenario": "moonlight.conformance",
      "variant": variant,
      "generation": 1,
      "revision": 1,
      "frame": 1,
      "observation": Json::object(observation),
    },
    "image": @base64.encode(bytes),
    "digest": digest.unwrap_or("sha256:" + hex(@crypto.sha256(bytes))),
    "pixelWidth": 1,
    "pixelHeight": 1,
  }
}

///|
/// Ingests `bytes` as `Home` of Sky, in `variant`: as a capture of the
/// profile on an iPhone by default, or as `capture`, or with `png` a PNG
/// alone, of unknown provenance.
async fn shot(
  db : String,
  dir : String,
  bytes : Bytes,
  variant~ : String = "",
  capture? : Json,
  png~ : Bool = false,
) -> Json {
  let file = if png {
    @fs.write_binary(dir + "/shot.png", bytes)
    dir + "/shot.png"
  } else {
    let json = capture.unwrap_or(profile_capture(bytes, variant~))
    @fs.write_text(dir + "/shot.json", json.stringify())
    dir + "/shot.json"
  }
  guard handle(
      Ingest(
        project="Sky",
        shots=["Home=" + file],
        dry_run=false,
        scenario=if png { "moonlight.conformance" } else { "" },
        variant=if png { variant } else { "" },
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
/// Each command these tests ask, as the binary asks it: through `handle`.
async fn proposed(db : String, json : Json) -> @core.Answer {
  handle(Propose(proposal=json.stringify()), db~)
}

///|
async fn decided(db : String, json : Json) -> @core.Answer {
  handle(Decide(verdict=json.stringify()), db~)
}

///|
async fn enrolled(db : String, json : Json) -> @core.Answer {
  handle(Enroll(registration=json.stringify()), db~)
}

///|
async fn judged(db : String) -> @core.Answer {
  handle(Verdicts, db~)
}

///|
/// `request`, its subject as `moonlight request` names it.
async fn requested(db : String, json : Json) -> @core.Answer {
  let field = (key : String) => {
    match json {
      Object(o) if o.get(key) is Some(String(value)) => value
      _ => ""
    }
  }
  let version = match json {
    Object(o) if o.get("version") is Some(Number(n, ..)) => Some(n.to_int())
    _ => None
  }
  handle(
    RequestReview(
      version~,
      project=field("project"),
      flow=field("flow"),
      note=field("note"),
    ),
    db~,
  )
}

///|
/// A receipt's JSON, `null` for any other answer.
async fn received(db : String, request : @core.Request) -> Json {
  match handle(request, db~) {
    Receipt(body~) => @json.parse(body) catch { _ => Json::null() }
    _ => Json::null()
  }
}

///|
async fn owner_of(db : String) -> Json {
  received(db, Owner)
}

///|
async fn flows_of(db : String) -> Json {
  received(db, Flows)
}

///|
/// Whether `json` signs the owner in over `nonce`'s statement.
async fn signs_in(db : String, nonce : String, json : Json) -> Bool {
  handle(SignIn(nonce~, assertion=json.stringify()), db~) is Receipt(..)
}

///|
fn text(answer : @core.Answer) -> String {
  ToJson::to_json(answer).stringify()
}

///|
/// The statement `propose` answers for `json`.
async fn statement(db : String, json : Json) -> String {
  guard proposed(db, json) is Receipt(body~) &&
    @json.parse(body) is Object(o) &&
    o.get("statement") is Some(String(statement)) else {
    fail("no statement for \{json.stringify()}")
  }
  statement
}

///|
/// Each verdict as `verdicts` lists it: (decision, verified, current, reason).
async fn listed(db : String) -> Array[(String, Bool, Bool, String)] {
  guard judged(db) is Receipt(body~) &&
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
      text(proposed(db, { "decision": "approve", "version": 1 })).contains(
        "请先登记主人",
      ),
    )
    let owner = Passkey::new(dir, "owner")
    let agent = Passkey::new(dir, "agent")
    assert_eq(text(enrolled(db, owner.enrollment(db))), "{\"changed\":true}")
    // The first enrollment holds: an agent's key cannot replace the owner's.
    assert_true(
      text(enrolled(db, agent.enrollment(db))).contains("主人已登记"),
    )
    let approve = statement(db, { "decision": "approve", "version": 1 })
    // Signed by another key under the owner's credential, or without
    // verification of the user, it is refused.
    let forged = agent.sign(approve)
    if forged is Object(o) {
      o["credential"] = "owner"
    }
    assert_true(text(decided(db, forged)).contains("签名无效"))
    assert_true(text(decided(db, agent.sign(approve))).contains("不是主人"))
    assert_true(
      text(decided(db, owner.sign(approve, flags=b'\x01'))).contains("验证"),
    )
    assert_eq(text(decided(db, owner.sign(approve))), "{\"changed\":true}")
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
    ignore(enrolled(db, owner.enrollment(db)))
    ignore(shot(db, dir, png(b'\x00'), variant="en"))
    let approve = statement(db, { "decision": "approve", "version": 1 })
    assert_eq(text(decided(db, owner.sign(approve))), "{\"changed\":true}")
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
    assert_true(text(decided(db, late)).contains("已过时"))
    let again = statement(db, { "decision": "approve", "version": 3 })
    assert_eq(text(decided(db, owner.sign(again))), "{\"changed\":true}")
    // Replaying the first signature after a later verdict is refused too.
    ignore(shot(db, dir, png(b'\x00'), variant="en"))
    let reopen = statement(db, { "decision": "reopen", "version": 4 })
    assert_eq(text(decided(db, owner.sign(reopen))), "{\"changed\":true}")
    assert_true(text(decided(db, owner.sign(reopen))).contains("已过时"))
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
      #|           {"name": "Save", "description": "Saved", "screen": "editor", "state": "saved"}],
      #| "target": {"platform": "ios", "deviceFamily": "iphone"}}
    ),
  )
  replay(root, { "platform": "ios", "deviceFamily": "iphone" }, iphone)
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
/// An iPhone, on device, as a replay's provider observes it.
let iphone : Json = {
  "platform": "ios",
  "deviceFamily": "iphone",
  "environment": "device",
  "osVersion": "26.0",
}

///|
/// Writes the save flow's last replay record, green, as `trot-cli replay`
/// does: `target` and `runtime` left out when `null`.
async fn replay(root : String, target : Json, runtime : Json) -> Unit {
  let record : Map[String, Json] = {
    "kind": "trot-cli.replay",
    "version": 1,
    "commit": "ef817f8",
    "verdict": "green",
    "findings": [],
    "pictures": [],
  }
  if target != Json::null() {
    record["target"] = target
  }
  if runtime != Json::null() {
    record["runtime"] = runtime
  }
  @fs.write_text(
    root + "/qa/flows/save/replay.json",
    Json::object(record).stringify(),
  )
}

///|
/// The requests `verdicts` lists: (note, superseded).
async fn asked(db : String) -> Array[(String, String)] {
  guard judged(db) is Receipt(body~) &&
    @json.parse(body) is Object(o) &&
    o.get("requests") is Some(Array(rows)) else {
    fail("no verdicts")
  }
  rows.map(row => {
    guard row is Object(r) &&
      r.get("note") is Some(String(note)) &&
      r.get("superseded") is Some(String(why)) else {
      panic()
    }
    (note, why)
  })
}

///|
async test "a flow bound to its target and replayed on its device takes a request and a verdict until its target changes" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    let root = ledger(dir, db)
    let flow : Json = { "project": "Sky", "flow": "save", "note": "ready" }
    assert_eq(text(requested(db, flow)), "{\"changed\":true}")
    assert_eq(asked(db), [("ready", "")])
    let approve : Json = {
      "decision": "approve",
      "project": "Sky",
      "flow": "save",
    }
    let signed = statement(db, approve)
    assert_true(signed.contains("\"target\":\"ios/iphone\""), msg=signed)
    assert_eq(text(decided(db, owner.sign(signed))), "{\"changed\":true}")
    assert_eq(listed(db), [("approve", true, true, "")])
    // The ledger binds the flow to the iPad now: the iPhone verdict and
    // request stand no more, with why.
    let definition = root + "/qa/flows/save/flow.json"
    @fs.write_text(
      definition,
      @fs.read_text(definition).replace(old="\"iphone\"", new="\"ipad\""),
    )
    guard listed(db) is [("approve", true, false, why)] else {
      fail("the verdict stood after its target changed")
    }
    assert_true(
      why.contains("目标平台从iOS · iPhone变为iOS · iPad"),
      msg=why,
    )
    guard asked(db) is [("ready", why)] else { fail("no request") }
    assert_true(why.contains("目标平台"), msg=why)
  })
}

///|
async test "a flow not bound to a target, or not last replayed on its target's device, is superseded and refused" {
  with_dir((dir, db) => {
    let root = ledger(dir, db)
    let flow : Json = { "project": "Sky", "flow": "save" }
    assert_eq(text(requested(db, flow)), "{\"changed\":true}")
    // A request kept before flows had targets, as TodoTide's were.
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute("INSERT INTO requests(subject,note) VALUES(?,'legacy')", [
        Text(@review.flow_subject(project="Sky", flow="save").stringify()),
      ])
    })
    |> ignore
    store.close()
    let refused = (remedy : String) => {
      let answer = text(requested(db, flow))
      assert_true(answer.contains(remedy), msg=answer)
      guard asked(db) is [("", now), ("legacy", legacy)] else {
        fail("requests changed")
      }
      assert_true(answer.contains(now), msg="\{answer} / \{now}")
      assert_true(legacy.contains("trot-cli explore --target"), msg=legacy)
      now
    }
    let ios : Json = { "platform": "ios", "deviceFamily": "iphone" }
    let mac : Json = { "platform": "macos", "deviceFamily": "mac" }
    let runtime = (target : Json, environment : String) => {
      guard target is Object(t) else { return Json::null() }
      let r = t.copy()
      r["environment"] = Json::string(environment)
      Json::object(r)
    }
    // A record of another target, of none, or of no device runtime of the
    // family counts for nothing.
    for
      case in [
        (mac, iphone),
        (Json::null(), Json::null()),
        (ios, Json::null()),
        (ios, runtime(mac, "device")),
        (ios, runtime(ios, "simulator")),
      ] {
      replay(root, case.0, case.1)
      assert_true(refused("trot-cli replay").contains("iOS · iPhone"))
    }
    // A flow the ledger binds to no target.
    let definition = root + "/qa/flows/save/flow.json"
    let original = @fs.read_text(definition)
    @fs.write_text(
      definition,
      original.replace(
        old=",\n \"target\": {\"platform\": \"ios\", \"deviceFamily\": \"iphone\"}",
        new="",
      ),
    )
    assert_true(!@fs.read_text(definition).contains("target"))
    ignore(refused("trot-cli explore --target"))
  })
}

///|
async test "an equal image with a changed route or outcome reopens only the flow approval" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    ignore(shot(db, dir, png(b'\x00')))
    let root = ledger(dir, db)
    guard flows_of(db) is Object(listing) &&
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
      text(decided(db, owner.sign(statement(db, visual)))),
      "{\"changed\":true}",
    )
    assert_eq(
      text(decided(db, owner.sign(statement(db, flow)))),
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
        proposed(db, { "decision": "approve", "project": "Sky", "flow": "../x" }),
      ).contains("trot-cli"),
    )
  })
}

///|
async test "an agent's proposal is kept as a request and records no verdict" {
  with_dir((dir, db) => {
    ignore(shot(db, dir, png(b'\x00')))
    assert_eq(
      text(requested(db, { "version": 1, "note": "ready for review" })),
      "{\"changed\":true}",
    )
    assert_true(
      text(requested(db, { "version": 9 })).contains("没有这个版本"),
    )
    guard judged(db) is Receipt(body~) && @json.parse(body) is Object(o) else {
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
    assert_eq(refused, "6 > 4")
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
    assert_false(signs_in(db, "n1", owner.sign(statement)))
    ignore(enrolled(db, owner.enrollment(db)))
    assert_true(signs_in(db, "n1", owner.sign(statement)))
    assert_false(signs_in(db, "n2", owner.sign(statement)))
    assert_false(signs_in(db, "n1", agent.sign(statement)))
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
    assert_eq(text(enrolled(db, owner.enrollment(db))), "{\"changed\":true}")
    let approve = statement(db, { "decision": "approve", "version": 1 })
    assert_eq(text(decided(db, owner.sign(approve))), "{\"changed\":true}")
    guard judged(db) is Receipt(body~) &&
      @json.parse(body) is Object(answer) &&
      answer.get("owner") is Some(Object(fields) as enrolled) &&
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
    let verify = [
      "dgst",
      "-sha256",
      "-verify",
      pinned + "/key.der",
      "-keyform",
      "DER",
      "-signature",
      pinned + "/sig",
      pinned + "/msg",
    ]
    openssl(verify)
    // The same check refuses a message the owner did not sign.
    @fs.write_binary(pinned + "/msg", b"not the owner's")
    let refused = @process.run(
      "/usr/bin/openssl",
      verify,
      stdout=Collect,
      stderr=Collect,
    )
    assert_true(refused.exit_code != 0)
  })
}

///|
/// The library's versions: (id, target, eligibility).
async fn library_versions(db : String) -> Array[(Int32, String, String)] {
  guard handle(Feedback, db~) is Receipt(body~) &&
    @json.parse(body) is Object(o) &&
    o.get("versions") is Some(Array(rows)) else {
    fail("no library")
  }
  let all = rows.map(row => {
    guard row is Object(r) &&
      r.get("id") is Some(Number(id, ..)) &&
      r.get("target") is Some(String(target)) &&
      r.get("eligibility") is Some(String(eligibility)) else {
      panic()
    }
    (id.to_int(), target, eligibility)
  })
  all.sort()
  all
}

///|
async test "only a capture on the target's own device stands for it, whatever its pixels" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    let pixels = png(b'\x00')
    // The same pixels from a Mac, an iOS app on an Apple silicon Mac, a
    // simulator, a session without a target, a PNG alone and a capture
    // whose digest is not its PNG's.
    ignore(
      shot(
        db,
        dir,
        pixels,
        capture=profile_capture(pixels, host="macos/mac/device"),
      ),
    )
    ignore(
      shot(
        db,
        dir,
        pixels,
        capture=profile_capture(pixels, host="ios/mac/compatibility"),
      ),
    )
    ignore(
      shot(
        db,
        dir,
        pixels,
        capture=profile_capture(pixels, host="ios/iphone/simulator"),
      ),
    )
    ignore(
      shot(
        db,
        dir,
        pixels,
        capture=profile_capture(pixels, target="", host="macos/mac/device"),
      ),
    )
    ignore(shot(db, dir, pixels, png=true))
    ignore(
      shot(db, dir, pixels, capture=profile_capture(pixels, digest="sha256:00")),
    )
    // Pixels whose size disagrees with the observation's bounds and scale.
    let wide = profile_capture(pixels)
    if wide is Object(c) &&
      c.get("state") is Some(Object(state)) &&
      state.get("observation") is Some(Object(o)) {
      o["scale"] = 3
    }
    ignore(shot(db, dir, pixels, capture=wide))
    assert_eq(library_versions(db), [
      (1, "ios/iphone", "target-mismatch"),
      (2, "ios/iphone", "target-mismatch"),
      (3, "ios/iphone", "target-mismatch"),
      (4, "", "target-mismatch"),
      (5, "", "unknown-provenance"),
      (6, "ios/iphone", "digest-mismatch"),
      (7, "ios/iphone", "inconsistent-observation"),
    ])
    // None of them is asked about, proposed or made current.
    for id in 1..<=7 {
      assert_true(
        text(proposed(db, { "decision": "approve", "version": id })).contains(
          "认可",
        ),
      )
      assert_true(
        text(requested(db, { "version": id })).contains("只作历史") ||
        text(requested(db, { "version": id })).contains("不能用于认可"),
      )
    }
    // The iPhone's own capture of the same pixels is a version of its own,
    // and the only one the owner can approve.
    guard shot(db, dir, pixels) is Object(iphone) &&
      iphone.get("id") is Some(Number(n, ..)) else {
      fail("no version")
    }
    let id = n.to_int()
    assert_eq(id, 8)
    let approve = statement(db, { "decision": "approve", "version": id })
    assert_eq(text(decided(db, owner.sign(approve))), "{\"changed\":true}")
    // A Mac capture afterwards neither replaces nor reopens it.
    ignore(
      shot(
        db,
        dir,
        pixels,
        capture=profile_capture(pixels, host="macos/mac/device"),
      ),
    )
    assert_eq(listed(db), [("approve", true, true, "")])
    // A statement the owner signs, edited to cover another host's version
    // or a subject without a target, is refused.
    let forged = approve.replace(old="\"version\":8", new="\"version\":1")
    assert_true(text(decided(db, owner.sign(forged))).contains("已过时"))
    let untargeted = approve.replace(old=",\"target\":\"ios/iphone\"", new="")
    assert_true(untargeted != approve)
    assert_true(
      text(decided(db, owner.sign(untargeted))).contains("只作历史"),
    )
  })
}

///|
async test "a request about an image without provenance is kept as history, superseded" {
  with_dir((dir, db) => {
    ignore(shot(db, dir, png(b'\x00'), variant="iphone-light", png=true))
    // A request an earlier release kept, as TodoTide's were.
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO requests(subject,note) VALUES(?,'Approve only if it looks right')",
        [
          Text(
            @review.visual_subject(
              project="Sky",
              screen="Home",
              scenario="moonlight.conformance",
              variant="iphone-light",
            ).stringify(),
          ),
        ],
      )
    })
    |> ignore
    store.close()
    assert_true(text(requested(db, { "version": 1 })).contains("只作历史"))
    guard judged(db) is Receipt(body~) &&
      @json.parse(body) is Object(o) &&
      o.get("requests") is Some(Array([Object(asked)])) else {
      fail("no requests")
    }
    assert_eq(asked.get("note"), Some("Approve only if it looks right"))
    guard asked.get("superseded") is Some(String(why)) else { fail(body) }
    assert_true(why.contains("重新截取"))
  })
}

///|
async test "verify answers each of the protocol's verification fixtures" {
  // The fixtures come from node_modules, which git ignores, so a mutant's
  // copy of the module has none (`slimfit help mutants-scope`).
  if @env.get_env_var("SLIMFIT_MUTANT") is Some(_) {
    return
  }
  let profile = @json.parse(
    @fs.read_text(
      "node_modules/moonlight-protocol/profile/moonlight.profile.json",
    ),
  )
  guard profile is Object(p) && p.get("verifications") is Some(Array(cases)) else {
    fail("no verifications")
  }
  assert_true(cases.length() >= 13)
  for case in cases {
    guard case is Object(c) && c.get("name") is Some(String(name)) else {
      fail("no case")
    }
    let expected = match c.get("expect") {
      Some(String(reason)) => reason
      _ => ""
    }
    let actual = match c.get("latest") {
      Some(Object(_) as latest) =>
        @review.verify(c["target"], c["capture"], latest~)
      _ => @review.verify(c["target"], c["capture"])
    }
    assert_eq((name, actual), (name, expected))
    // A satisfied capture is answered with its runtime's environment.
    if c.get("satisfied") is Some(String(environment)) {
      let observation = match c.get("capture") {
        Some(Object(capture)) =>
          @review.observation_of(capture.get("state").unwrap_or(Json::null()))
        _ => Json::null()
      }
      assert_eq(
        (name, @review.environment_of(observation)),
        (name, environment),
      )
    }
  }
}

///|
async test "an iOS app on a Mac stands for the iPhone only where its target accepts compatibility" {
  with_dir((dir, db) => {
    let pixels = png(b'\x00')
    let both = ["device", "compatibility"]
    for
      capture in [
        profile_capture(pixels, accept=both, host="ios/mac/compatibility"),
        profile_capture(pixels, host="ios/mac/compatibility"),
        profile_capture(pixels, accept=both, host="ios/iphone/simulator"),
        profile_capture(pixels, accept=both, host="ios/mac/virtual-machine"),
        profile_capture(pixels, accept=both, host="ipados/mac/compatibility"),
      ] {
      ignore(shot(db, dir, pixels, capture~))
    }
    assert_eq(library_versions(db), [
      (1, "ios/iphone", ""),
      (2, "ios/iphone", "target-mismatch"),
      (3, "ios/iphone", "target-mismatch"),
      (4, "ios/iphone", "target-mismatch"),
      (5, "ios/iphone", "target-mismatch"),
    ])
    // The eligible one keeps its environment, never shown as device.
    guard handle(Feedback, db~) is Receipt(body~) &&
      @json.parse(body) is Object(o) &&
      o.get("versions") is Some(Array(rows)) &&
      rows.search_by(r => r is Object(v) && v.get("id") == Some(1)) is Some(i) &&
      rows[i] is Object(first) else {
      fail("no library")
    }
    assert_eq(
      @review.environment_of(first.get("observation").unwrap_or(Json::null())),
      "compatibility",
    )
    // It can be asked about, as the owner chose for this target.
    assert_false(text(requested(db, { "version": 1 })).contains("只作历史"))
  })
}
