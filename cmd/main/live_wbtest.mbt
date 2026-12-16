///|
/// What the stub provider received of each session, and what a test sets it
/// to do: `stale`, that session's next screenshot shows the frame before the
/// one it is taken during.
priv struct Stub {
  clicks : Map[String, Int32]
  scrolls : Map[String, Int32]
  stale : Map[String, Bool]
  /// The app each new session answers it shows, `null` for none: the stub
  /// serves profile 1.3 until a test gives it one, and then 1.4.
  mut app : Json
}

///|
/// The frame the stub shows now, and the one a stale screenshot shows.
let png : Bytes = @base64.decode(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgiPgPAAGzAVj4UtvuAAAAAElFTkSuQmCC",
) catch {
  _ => panic()
}

///|
let stale_png : Bytes = @base64.decode(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMIiPgPAAKjAaisxwbQAAAAAElFTkSuQmCC",
) catch {
  _ => panic()
}

///|
/// A provider of the profile reduced to what these tests read: each session
/// one scene with one button over a scrollable list.
async fn stub_provider(stub : Stub) -> @moonback.App {
  let { clicks, scrolls, stale, .. } = stub
  let advanced : Map[String, Int32] = Map([])
  let selected : Map[String, Json] = Map([])
  let mut next = 0
  let value = (json : Json) => {
    let wrapped : Json = { "value": json }
    wrapped
  }
  @moonback.App(ctx => {
    // A Mac, on which an iOS app runs only in compatibility mode.
    let mac : Json = {
      "platform": "macos",
      "deviceFamily": "mac",
      "environment": "device",
      "osVersion": "26.2",
    }
    let compatible : Json = {
      "platform": "ios",
      "deviceFamily": "mac",
      "environment": "compatibility",
      "osVersion": "26.2",
    }
    // An iPad it reports but never opens a session on: each answers as the
    // Mac.
    let ipad : Json = {
      "platform": "ios",
      "deviceFamily": "ipad",
      "environment": "device",
      "osVersion": "26.2",
    }
    ctx.get("/status", (_, res) => {
      res.send_json(
        value({
          "ready": true,
          "message": "ready",
          "moonlight:provider": "stub",
          "moonlight:profiles": ["1.2", "1.3"],
          "moonlight:runtimes": [mac, compatible, ipad],
        }),
      )
    })
    ctx.post("/session", (req, res) => {
      next += 1
      clicks["s\{next}"] = 0
      let body = (req.body.json() catch { _ => Json::null() }).stringify()
      let asked = body.contains("moonlight:target")
      // Only a client that asks for 1.3 and names the opt-in is served from
      // the iOS app on this Mac.
      let opted = body.contains("\"moonlight:profile\":\"1.3\"") &&
        body.contains("\"accept\":[\"device\",\"compatibility\"]")
      let capabilities : Map[String, Json] = if opted {
        { "moonlight:runtime": compatible }
      } else if asked {
        { "moonlight:runtime": mac }
      } else {
        {}
      }
      capabilities["moonlight:profile"] = Json::string(
        if stub.app is Null {
          "1.3"
        } else {
          "1.4"
        },
      )
      if !(stub.app is Null) {
        capabilities["moonlight:app"] = stub.app
      }
      res.send_json(
        value({
          "sessionId": "s\{next}",
          "capabilities": Json::object(capabilities),
        }),
      )
    })
    let state = (id : String) => {
      let json : Json = {
        "provider": "stub",
        "session": id,
        "scenario": "demo",
        "variant": selected
        .get(id)
        .unwrap_or({
          "locale": "en",
          "appearance": "light",
          "width": 1,
          "height": 1,
        }),
        "generation": 1,
        "revision": clicks.get(id).unwrap_or(0),
        "frame": clicks.get(id).unwrap_or(0) + advanced.get(id).unwrap_or(0) + 1,
      }
      json
    }
    ctx.get("/session/:id/moonlight/state", (req, res) => {
      res.send_json(value(state(req.params["id"].to_owned())))
    })
    ctx.post("/session/:id/moonlight/select", (req, res) => {
      let id = req.params["id"].to_owned()
      guard req.body.json() is Object(o) &&
        o.get("scenario") == Some(Json::string("demo")) &&
        o.get("variant") is Some(variant) else {
        return res.send_json(
          value({ "error": "invalid argument", "message": "no such scenario" }),
          status=400,
        )
      }
      selected[id] = variant
      res.send_json(value(state(id)))
    })
    ctx.get("/session/:id/moonlight/scenarios", (_, res) => {
      res.send_json(
        value({
          "scenarios": [
            {
              "id": "demo",
              "title": "Demo start",
              "variants": [
                {
                  "locale": "en",
                  "appearance": "light",
                  "width": 1,
                  "height": 1,
                },
              ],
            },
          ],
        }),
      )
    })
    ctx.get("/session/:id/moonlight/inspect", (req, res) => {
      let id = req.params["id"].to_owned()
      res.send_json(
        value({
          "state": state(id),
          "controls": [
            {
              "element": "\{id}.e0",
              "semanticId": "go",
              "role": "button",
              "label": "Go",
              "traits": ["button"],
              "rect": { "x": 0, "y": 0, "width": 1, "height": 1 },
            },
            {
              "element": "\{id}.e1",
              "semanticId": "list",
              "role": "list",
              "label": "List",
              "traits": ["scrollable"],
              "rect": {
                "x": 0,
                "y": 2 - scrolls.get(id).unwrap_or(0),
                "width": 4,
                "height": 4,
              },
            },
          ],
        }),
      )
    })
    // A stale screenshot is of the frame before: one arrived while it was
    // taken.
    ctx.get("/session/:id/screenshot", (req, res) => {
      let id = req.params["id"].to_owned()
      let shown = if stale.get(id).unwrap_or(false) {
        stale[id] = false
        advanced[id] = advanced.get(id).unwrap_or(0) + 1
        stale_png
      } else {
        png
      }
      res.send_json(value(Json::string(@base64.encode(shown))))
    })
    ctx.post("/session/:id/actions", (req, res) => {
      let id = req.params["id"].to_owned()
      scrolls[id] = scrolls.get(id).unwrap_or(0) + 1
      res.send_json(value(Json::null()))
    })
    ctx.post("/session/:id/element/:element/click", (req, res) => {
      let id = req.params["id"].to_owned()
      // A handle of another session is no element here.
      guard req.params["element"].has_prefix(id + ".") else {
        return res.send_json(
          value({ "error": "no such element", "message": "foreign" }),
          status=404,
        )
      }
      clicks[id] = clicks.get(id).unwrap_or(0) + 1
      res.send_json(value(Json::null()))
    })
  })
}

///|
/// Moonlight serving live sessions on the stub provider, for `body` to call.
async fn with_live(body : async (String, String, Stub) -> Unit) -> Unit {
  with_store(db => {
    let received = {
      clicks: Map([]),
      scrolls: Map([]),
      stale: Map([]),
      app: Json::null(),
    }
    let stub = stub_provider(received)
    defer stub.close()
    let upstream = @moonback.listen(host="127.0.0.1", port=0)
    let sessions = @live.Sessions::new([
      @live.Provider::new("http://\{upstream.local_addr()}"),
    ])
    serve(db, { "/index.html": b"Moonlight" }, sessions~, app => {
      let listener = @moonback.listen(host="127.0.0.1", port=0)
      @async.with_task_group(group => {
        group.spawn_bg(no_wait=true, () => stub.serve(upstream))
        group.spawn_bg(no_wait=true, () => app.serve(listener))
        body("http://\{listener.local_addr()}", db, received)
      })
    })
  })
}

///|
async fn live_call(
  url : String,
  token : String,
  path : String,
  body? : Json,
) -> (Int32, Json) {
  let (res, answer) = match body {
    Some(json) =>
      @http.request_text(Post, url + path, json.stringify(), headers={
        "X-Moonlight": "live",
        "X-Moonlight-Live": token,
      })
    None => @http.get(url + path, headers={ "X-Moonlight-Live": token })
  }
  let text = answer.text()
  (res.code, @json.parse(text) catch { _ => Json::null() })
}

///|
async fn open_live(url : String) -> (String, String) {
  let (_, json) = live_call(url, "", "/live", body={})
  guard json is Object(o) &&
    o.get("id") is Some(String(id)) &&
    o.get("token") is Some(String(token)) else {
    fail("no session: \{json.stringify()}")
  }
  (id, token)
}

///|
async test "an action reaches only the scene of the session whose token sent it" {
  with_live((url, _, stub) => {
    let (a, ta) = open_live(url)
    let (b, tb) = open_live(url)
    assert_true(a != b && ta != tb)
    let (acted, record) = live_call(url, ta, "/live/\{a}/act", body={
      "kind": "click",
      "semanticId": "go",
    })
    assert_eq(acted, 200, msg=record.stringify())
    // Another session's token reaches nothing, read or act.
    let (foreign, _) = live_call(url, tb, "/live/\{a}/act", body={
      "kind": "click",
      "semanticId": "go",
    })
    let (peek, _) = live_call(url, tb, "/live/\{a}/state")
    let (blank, _) = live_call(url, "", "/live/\{b}/state")
    assert_eq((foreign, peek, blank), (404, 404, 404))
    assert_eq(stub.clicks, { "s1": 1, "s2": 0 })
    // Only the owner, signed in, lists the sessions.
    let (listed, _) = live_call(url, ta, "/live")
    assert_eq(listed, 403)
  })
}

///|
async test "a frame is shown and forgotten until a capture keeps it as a version" {
  with_live((url, db, _) => {
    let (a, token) = open_live(url)
    let (res, _) = @http.get(url + "/live/\{a}/frame", headers={
      "X-Moonlight-Live": token,
    })
    assert_eq(res.code, 200)
    let count = () => {
      let store = @db.open(db, migrations=@core.migrations)
      defer store.close()
      store.read(tx => tx.query("SELECT count(*) FROM versions", [])[0].int(0))
    }
    assert_eq(count(), 0)
    let (kept, receipt) = live_call(url, token, "/live/\{a}/capture", body={
      "project": "Demo",
      "screen": "Start",
    })
    assert_eq(kept, 200, msg=receipt.stringify())
    assert_eq(count(), 1)
    let store = @db.open(db, migrations=@core.migrations)
    defer store.close()
    let row = store.read(tx => {
      let row = tx.query("SELECT scenario,variant,provenance FROM versions", [])[0]
      (row.text(0), row.text(1), @json.parse(row.text(2)))
    })
    guard row is ("demo", "en light 1×1", Object(provenance)) else {
      fail("provenance")
    }
    assert_eq(provenance.get("session"), Some("s1"))
  })
}

///|
async test "a frame that arrives during a screenshot is taken again" {
  with_live((url, _, stub) => {
    let (a, token) = open_live(url)
    stub.stale["s1"] = true
    let (res, body) = @http.get(url + "/live/\{a}/frame", headers={
      "X-Moonlight-Live": token,
    })
    assert_eq(res.code, 200)
    assert_eq(body.binary(), png)
  })
}

///|
async test "a scroll names its container as changed only when what it shows moved" {
  with_live((url, _, _) => {
    let (a, token) = open_live(url)
    let (code, record) = live_call(url, token, "/live/\{a}/act", body={
      "kind": "scroll",
      "semanticId": "list",
      "dy": 1,
    })
    assert_eq(code, 200, msg=record.stringify())
    guard record is Object(r) && r.get("outcome") is Some(Object(outcome)) else {
      fail(record.stringify())
    }
    assert_eq(outcome.get("changed"), Some(["list"]))
  })
}

///|
async test "a session for a target opens only on a device of that target, and keeps it" {
  with_live((url, _, _) => {
    // An iOS app on this Mac, in compatibility mode, never serves the
    // iPhone: no session opens, and the answer says what to connect.
    let (refused, why) = live_call(url, "", "/live", body={
      "target": { "platform": "ios", "deviceFamily": "iphone" },
    })
    guard why is Object(w) && w.get("error") is Some(String(message)) else {
      fail(why.stringify())
    }
    assert_eq((refused, w.get("reason")), (409, Some("target-unavailable")))
    assert_true(message.contains("iPhone真机"), msg=message)
    assert_true(message.contains("兼容模式（不是真机）"), msg=message)
    // A provider that reports the iPad but opens the session on the Mac is
    // not used: the answer names the runtime it gave.
    let (lied, told) = live_call(url, "", "/live", body={
      "target": { "platform": "ios", "deviceFamily": "ipad" },
    })
    guard told is Object(t) && t.get("error") is Some(String(gave)) else {
      fail(told.stringify())
    }
    assert_eq((lied, t.get("reason")), (409, Some("target-unavailable")))
    assert_true(gave.contains("iPad真机"), msg=gave)
    // The Mac serves the Mac, for the session's life: another target is
    // another session.
    let (opened, session) = live_call(url, "", "/live", body={
      "target": { "platform": "macos", "deviceFamily": "mac" },
    })
    guard session is Object(o) &&
      o.get("id") is Some(String(id)) &&
      o.get("token") is Some(String(token)) else {
      fail(session.stringify())
    }
    assert_eq(opened, 200)
    let (switched, answer) = live_call(url, token, "/live/\{id}/select", body={
      "scenario": "demo",
      "target": { "platform": "ios", "deviceFamily": "iphone" },
    })
    guard answer is Object(a) else { fail(answer.stringify()) }
    assert_eq((switched, a.get("reason")), (409, Some("target-switch")))
    let (_, listed) = live_call(url, "", "/live/targets")
    guard listed is Object(l) && l.get("targets") is Some(Array(targets)) else {
      fail(listed.stringify())
    }
    let available = targets.filter_map(t => {
      match t {
        Object(t) if t.get("available") is Some(True) =>
          t.get("key").map(k => k.stringify())
        _ => None
      }
    })
    assert_eq(available, ["\"macos/mac\"", "\"ios/ipad\""])
  })
}

///|
async test "a target that accepts compatibility passes its opt-in through and opens on the Mac's iOS app" {
  with_live((url, _, _) => {
    let target : Json = {
      "platform": "ios",
      "deviceFamily": "iphone",
      "accept": ["device", "compatibility"],
    }
    let (opened, session) = live_call(url, "", "/live", body={
      "target": target,
    })
    guard session is Object(o) && o.get("runtime") is Some(Object(runtime)) else {
      fail(session.stringify())
    }
    assert_eq(opened, 200)
    assert_eq(o.get("target"), Some(target))
    assert_eq(runtime.get("environment"), Some("compatibility"))
  })
}

///|
/// The rows of `/live/targets` at `path`, by key.
async fn listed_targets(url : String, path : String) -> Map[String, Json] {
  let (_, listed) = live_call(url, "", path)
  guard listed is Object(l) && l.get("targets") is Some(Array(targets)) else {
    fail(listed.stringify())
  }
  let rows : Map[String, Json] = Map([])
  for t in targets {
    if t is Object(o) && o.get("key") is Some(String(key)) {
      rows[key] = t
    }
  }
  rows
}

///|
async test "the targets list a target available in compatibility mode only when asked for the opt-in" {
  with_live((url, _, _) => {
    let plain = listed_targets(url, "/live/targets")
    guard plain.get("ios/iphone") is Some(Object(iphone)) else {
      fail(Json::object(plain).stringify())
    }
    assert_eq(iphone.get("available"), Some(false))
    let opted = listed_targets(url, "/live/targets?accept=compatibility")
    guard opted.get("ios/iphone") is Some(Object(iphone)) &&
      iphone.get("runtime") is Some(Object(runtime)) &&
      iphone.get("target") is Some(target) else {
      fail(Json::object(opted).stringify())
    }
    assert_eq(iphone.get("available"), Some(true))
    assert_eq(runtime.get("environment"), Some("compatibility"))
    // A target a device serves is still served by it, device only.
    guard opted.get("macos/mac") is Some(Object(mac)) &&
      mac.get("runtime") is Some(Object(on_mac)) else {
      fail(Json::object(opted).stringify())
    }
    assert_eq(on_mac.get("environment"), Some("device"))
    assert_eq(mac.get("target"), Some(@review.target_of_key("macos/mac")))
    // The row's target, opt-in and all, opens the session it promises.
    let (opened, session) = live_call(url, "", "/live", body={
      "target": target,
    })
    guard session is Object(o) && o.get("runtime") is Some(Object(served)) else {
      fail(session.stringify())
    }
    assert_eq(opened, 200)
    assert_eq(served.get("environment"), Some("compatibility"))
  })
}

///|
/// The versions and notes the store at `db` keeps: each version's project
/// and screen, and each note's version, shape and text.
async fn kept_notes(db : String) -> (Array[String], Array[String]) {
  let store = @db.open(db, migrations=@core.migrations)
  defer store.close()
  store.read(tx => {
    (
      tx
      .query("SELECT id,project,screen FROM history ORDER BY id", [])
      .map(r => "\{r.int(0)} \{r.text(1)} \{r.text(2)}"),
      tx
      .query(
        "SELECT version,x,y,width,height,body FROM annotations ORDER BY id",
        [],
      )
      .map(r => {
        "\{r.int(0)} \{r.double(1)},\{r.double(2)} \{r.double(3)}×\{r.double(4)} \{r.text(5)}"
      }),
    )
  })
}

///|
async test "a provider older than profile 1.4 cannot be annotated, and says which profile it must serve" {
  with_live((url, db, _) => {
    let (a, token) = open_live(url)
    let (_, state) = live_call(url, token, "/live/\{a}/state")
    guard state is Object(s) && s.get("annotation") is Some(String(why)) else {
      fail(state.stringify())
    }
    assert_true(why.contains("1.3") && why.contains("1.4"), msg=why)
    let (refused, answer) = live_call(url, token, "/live/\{a}/annotate", body={
      "frame": 1,
      "notes": [{ "x": 0.5, "y": 0.5, "text": "Lift", "token": "t1" }],
    })
    guard answer is Object(o) else { fail(answer.stringify()) }
    assert_eq((refused, o.get("reason")), (409, Some("no-app")))
    assert_eq(o.get("error"), Some(Json::string(why)))
    assert_eq(kept_notes(db), ([], []))
  })
}

///|
async test "notes on one frozen frame make one version of the scene under the app's project" {
  with_live((url, db, stub) => {
    stub.app = {
      "project": "Demo",
      "origin": "https://example.invalid/demo.git",
      "root": "",
    }
    let (a, token) = open_live(url)
    let (_, state) = live_call(url, token, "/live/\{a}/state")
    guard state is Object(s) && s.get("annotation") is Some(String("")) else {
      fail(state.stringify())
    }
    // Notes on a frame the app has left are refused: they would mark
    // pixels nobody saw.
    let (moved, why) = live_call(url, token, "/live/\{a}/annotate", body={
      "frame": 7,
      "notes": [{ "x": 0.5, "y": 0.5, "text": "Lift", "token": "t0" }],
    })
    guard why is Object(w) else { fail(why.stringify()) }
    assert_eq((moved, w.get("reason")), (409, Some("frame-changed")))
    // A box past the frame's edge is no note.
    let (outside, _) = live_call(url, token, "/live/\{a}/annotate", body={
      "frame": 1,
      "notes": [
        {
          "x": 0.5,
          "y": 0.5,
          "width": 0.6,
          "height": 0.1,
          "text": "Wide",
          "token": "t0",
        },
      ],
    })
    assert_eq(outside, 409)
    let notes : Json = [
      { "x": 0.25, "y": 0.5, "text": "Lift the title", "token": "t1" },
      {
        "x": 0.1,
        "y": 0.2,
        "width": 0.5,
        "height": 0.25,
        "text": "Tighten this group",
        "token": "t2",
      },
    ]
    let (sent, receipt) = live_call(url, token, "/live/\{a}/annotate", body={
      "frame": 1,
      "notes": notes,
    })
    assert_eq(sent, 200, msg=receipt.stringify())
    guard receipt is Object(r) && r.get("annotations") is Some(Array(ids)) else {
      fail(receipt.stringify())
    }
    assert_eq(ids.length(), 2)
    assert_eq(r.get("project"), Some("Demo"))
    // Sent again, as a retry, it keeps nothing more.
    let (again, _) = live_call(url, token, "/live/\{a}/annotate", body={
      "frame": 1,
      "notes": notes,
    })
    assert_eq(again, 200)
    assert_eq(
      kept_notes(db),
      (
        ["1 Demo Demo start"],
        [
          "1 0.25,0.5 0×0 Lift the title", "1 0.1,0.2 0.5×0.25 Tighten this group",
        ],
      ),
    )
  })
}

///|
/// A Git repository at a new directory under `dir`, its `origin` the app's,
/// with one commit: the commit's SHA.
async fn app_repository(root : String) -> String {
  let git = (args : Array[String]) => {
    @process.run(
      "git",
      [
        "-C", root, "-c", "user.name=Fixture", "-c", "user.email=test@example.invalid",
        ..args,
      ],
      stdout=Collect,
    )
    .stdout_text()
    .trim()
    .to_owned()
  }
  @fs.mkdir(root)
  ignore(git(["init", "-q"]))
  ignore(git(["remote", "add", "origin", "https://example.invalid/demo.git"]))
  ignore(git(["commit", "--allow-empty", "-qm", "Fixture"]))
  git(["rev-parse", "HEAD"])
}

///|
async test "a box selection copies a context an agent finds its way from, and its image command draws the box" {
  with_live((url, db, stub) => {
    @scratch.with_dir("context", dir => {
      let dir = @fs.realpath(dir)
      let root = dir + "/demo"
      let commit = app_repository(root)
      // The project's notes stay local: nothing is registered with Factorium.
      ignore(@service.handle(Bind(project="Demo", checkout=None), db~))
      stub.app = {
        "project": "Demo",
        "origin": "https://example.invalid/demo.git",
        "root": root,
      }
      let (_, opened) = live_call(url, "", "/live", body={
        "target": { "platform": "macos", "deviceFamily": "mac" },
      })
      guard opened is Object(o) &&
        o.get("id") is Some(String(a)) &&
        o.get("token") is Some(String(token)) else {
        fail(opened.stringify())
      }
      let box : Json = {
        "x": 0.1,
        "y": 0.2,
        "width": 0.3,
        "height": 0.1,
        "text": "Lift the title",
      }
      let (code, answer) = live_call(url, token, "/live/\{a}/context", body={
        "frame": 1,
        "marks": [box],
      })
      assert_eq(code, 200, msg=answer.stringify())
      guard answer is Object(r) &&
        r.get("markdown") is Some(String(markdown)) &&
        r.get("discussion") is Some(Number(d, ..)) &&
        r.get("version") is Some(Number(v, ..)) else {
        fail(answer.stringify())
      }
      let (d, v) = (d.to_int(), v.to_int())
      let command = "moonlight image \{v} --box 0.1,0.2,0.3,0.1 --out /tmp/moonlight-discussion-\{d}.png --db '\{db}'"
      for
        said in [
          "Project: Demo",
          "origin `https://example.invalid/demo.git`",
          "local root `\{root}`",
          "commit `\{commit}`",
          "Scene: Demo start (scenario `demo`), variant `en light 1×1`",
          "Target: macOS · Mac (`macos/mac`); runtime: macOS",
          "Box from (0.1, 0.2) points, 0.3×0.1 points; x 0.1, y 0.2, width 0.3, height 0.1 of the frame",
          "The owner wrote: \"Lift the title\"",
          "Hits `go`: \"Go\", traits button",
          "`\{command}`",
          "discussion \{d}",
          "`moonlight discuss \{d} proposal ",
          "`moonlight discuss \{d} change \"<what was done>\" --commit <sha>",
          "`moonlight discussion \{d} --db",
        ] {
        assert_true(markdown.contains(said), msg="\{said}\n---\n\{markdown}")
      }
      assert_true(!markdown.contains("`list`"), msg=markdown)
      // The command, run as copied but for where it writes, writes the frame
      // with the box drawn.
      let out = dir + "/frame.png"
      let exe = binary()
      let ran = @process.run(
        "sh",
        [
          "-c",
          exe +
          command[9:]
          .to_owned()
          .replace(old="/tmp/moonlight-discussion-\{d}.png", new=out),
        ],
        stdout=Collect,
        stderr=Collect,
        accepted_exit_code=_ => true,
      )
      assert_eq(ran.exit_code, 0, msg=ran.stderr_text() + ran.stdout_text())
      let drawn = @png.decode(@fs.read_binary(out), max_output=1024)
      let rgba = FixedArray::make(4, b'\x00')
      drawn.converter.rgba8(drawn.row(0), 1, rgba.mut_view())
      assert_eq((rgba[0], rgba[1], rgba[2]), (b'\xcc', b'\x48', b'\x1d'))
      // «发反馈» on the same frozen frame keeps its notes on that one
      // capture: one version, not two.
      let (sent, receipt) = live_call(url, token, "/live/\{a}/annotate", body={
        "frame": 1,
        "version": v,
        "notes": [
          {
            "x": 0.1,
            "y": 0.2,
            "width": 0.3,
            "height": 0.1,
            "text": "Lift the title",
            "token": "c1",
          },
        ],
      })
      assert_eq(sent, 200, msg=receipt.stringify())
      assert_eq(
        kept_notes(db),
        (["1 Demo Demo start"], ["1 0.1,0.2 0.3×0.1 Lift the title"]),
      )
    })
  })
}

///|
async test "the registry leads only to a loopback provider whose process runs and whose status agrees, and one that leaves ends its sessions" {
  @scratch.with_dir("registry", dir => {
    let stub = stub_provider({
      clicks: Map([]),
      scrolls: Map([]),
      stale: Map([]),
      app: Json::null(),
    })
    defer stub.close()
    let upstream = @moonback.listen(host="127.0.0.1", port=0)
    let url = "http://\{upstream.local_addr()}"
    // This process's pid, and one whose process has ended.
    let pid = async fn(script : String) -> Double {
      let ran = @process.run("/bin/sh", ["-c", script], stdout=Collect)
      @json.from_json(@json.parse(ran.stdout_text()))
    }
    let (runs, gone) = (pid("echo $PPID"), pid("echo $$"))
    let register = async fn(fields : Map[String, Json], name : String) -> Unit {
      let file : Map[String, Json] = {
        "url": Json::string(url),
        "pid": Json::number(runs),
        "profile": "1.3",
        "provider": "stub",
        "runtimes": [],
        "started": "2026-12-15T00:00:00Z",
      }
      for key, value in fields {
        file[key] = value
      }
      @fs.write_text("\{dir}/\{name}", Json::object(file).stringify())
    }
    let connected = async fn(sessions : @live.Sessions) -> Bool {
      sessions.discover(dir)
      sessions.targets() is Object(o) && o.get("connected") is Some(True)
    }
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => stub.serve(upstream))
      let sessions = @live.Sessions::new([])
      let refused : Array[Map[String, Json]] = [
        { "pid": Json::number(gone) },
        { "url": Json::string(url.replace(old="127.0.0.1", new="localhost")) },
        { "url": "http://example.com:80" },
        { "url": Json::string(url + "/") },
        { "provider": "another" },
        { "profile": "9.9" },
        { "started": Json::null() },
      ]
      for fields in refused {
        register(fields, "one.json")
        assert_false(connected(sessions), msg=Json::object(fields).stringify())
      }
      @fs.remove("\{dir}/one.json")
      // A file still being written is no provider's yet, by either name.
      for name in [".one.json", "one.json.tmp"] {
        register({}, name)
        assert_false(connected(sessions), msg=name)
      }
      register({}, "one.json")
      @fs.write_text("\{dir}/broken.json", "{")
      assert_true(connected(sessions))
      let session = sessions.open(Agent)
      let held = () => sessions.find(session.id, session.token) is Some(_)
      // One that answers late twice stays, and leaves the third time.
      register({ "provider": "another" }, "one.json")
      assert_true(connected(sessions) && connected(sessions) && held())
      assert_false(connected(sessions) || held())
      // One that takes its file away leaves at once, its sessions ended.
      register({}, "one.json")
      assert_true(connected(sessions))
      let again = sessions.open(Agent)
      // One given at the start is the same provider when it registers too.
      let given = @live.Sessions::new([@live.Provider::new(url)])
      assert_true(connected(given))
      assert_true(
        given.list() is Object(o) && o.get("providers") == Some([url]),
      )
      @fs.remove("\{dir}/one.json")
      assert_false(connected(sessions))
      assert_true(sessions.find(again.id, again.token) is None)
      // It stays whatever the registry says.
      let kept = given.open(Agent)
      assert_true(connected(given))
      assert_true(given.find(kept.id, kept.token) is Some(_))
    })
  })
}

///|
async test "a session asked for at a scene starts there or at the provider's start saying why" {
  with_live((url, _, _) => {
    let dark : Json = {
      "locale": "en",
      "appearance": "dark",
      "width": 1,
      "height": 1,
    }
    for case in [("demo", "dark", ""), ("gone", "light", "no such scenario")] {
      let (scenario, shown, why) = case
      let (code, opened) = live_call(url, "", "/live", body={
        "scenario": scenario,
        "variant": dark,
      })
      assert_eq(code, 200, msg=opened.stringify())
      guard opened is Object(o) &&
        o.get("id") is Some(String(id)) &&
        o.get("token") is Some(String(token)) else {
        fail("no session")
      }
      let (_, state) = live_call(url, token, "/live/\{id}/state")
      let text = state.stringify()
      assert_true(text.contains("\"appearance\":\"\{shown}\""), msg=text)
      assert_eq(text.contains("\"lost\":\"\""), why == "", msg=text)
      assert_true(text.contains(why), msg=text)
    }
  })
}
