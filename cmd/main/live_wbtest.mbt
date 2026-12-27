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
  /// The runtimes its status lists, and the frame every session shows.
  runtimes : Array[Json]
  shot : Bytes
  /// The variants its one scenario lists.
  variants : Array[Json]
  /// Whether the next state is of a session the provider no longer has.
  mut lost : Bool
}

///|
/// A stub that has received nothing, showing `app` on `runtimes`.
fn stub_of(
  app~ : Json = Json::null(),
  runtimes~ : Array[Json] = [on_mac, on_compatible, on_ipad],
  shot~ : Bytes = png,
  variants~ : Array[Json] = [
    { "locale": "en", "appearance": "light", "width": 1, "height": 1 },
  ],
) -> Stub {
  {
    clicks: Map([]),
    scrolls: Map([]),
    stale: Map([]),
    app,
    runtimes,
    shot,
    variants,
    lost: false,
  }
}

///|
/// A Mac, on which an iOS app runs only in compatibility mode.
let on_mac : Json = {
  "platform": "macos",
  "deviceFamily": "mac",
  "environment": "device",
  "osVersion": "26.2",
}

///|
let on_compatible : Json = {
  "platform": "ios",
  "deviceFamily": "mac",
  "environment": "compatibility",
  "osVersion": "26.2",
}

///|
let on_compatible_pad : Json = {
  "platform": "ipados",
  "deviceFamily": "mac",
  "environment": "compatibility",
  "osVersion": "26.2",
}

///|
/// An iPad a stub reports but never opens a session on: each answers as the
/// Mac.
let on_ipad : Json = {
  "platform": "ios",
  "deviceFamily": "ipad",
  "environment": "device",
  "osVersion": "26.2",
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
/// one scene with one button over a scrollable list, and two rows that share
/// a semantic ID.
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
    ctx.get("/status", (_, res) => {
      res.send_json(
        value({
          "ready": true,
          "message": "ready",
          "moonlight:provider": "stub",
          "moonlight:profiles": ["1.2", "1.3"],
          "moonlight:runtimes": Json::array(stub.runtimes),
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
        { "moonlight:runtime": on_compatible }
      } else if asked {
        { "moonlight:runtime": on_mac }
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
      if stub.lost {
        stub.lost = false
        return res.send_json(
          value({ "error": "invalid session id", "message": "gone" }),
          status=404,
        )
      }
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
              "variants": Json::array(stub.variants),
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
            {
              "element": "\{id}.e2",
              "semanticId": "row",
              "role": "button",
              "label": "Row",
              "traits": ["button"],
              "rect": { "x": 0, "y": 20, "width": 1, "height": 1 },
            },
            {
              "element": "\{id}.e3",
              "semanticId": "row",
              "role": "button",
              "label": "Row",
              "traits": ["button"],
              "rect": { "x": 0, "y": 30, "width": 1, "height": 1 },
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
        stub.shot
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
    let received = stub_of()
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
async test "an action acts on the one control it names, or the topmost under its point, else says why and touches none" {
  with_live((url, _, stub) => {
    let (a, token) = open_live(url)
    let acted = (action : Json) => {
      let (code, answer) = live_call(url, token, "/live/\{a}/act", body=action)
      (code, answer)
    }
    for
      refused in (
        [
          ({ "kind": "click", "semanticId": "gone" }, "missing-target"),
          ({ "kind": "click", "semanticId": "row" }, "ambiguous-target"),
          ({ "kind": "click", "x": 9, "y": 9 }, "missing-target"),
          ({ "kind": "click", "x": 0.5 }, ""),
        ] : Array[(Json, String)]) {
      let (action, reason) = refused
      let (code, answer) = acted(action)
      guard answer is Object(o) else { fail(answer.stringify()) }
      assert_eq((code, o.get("reason")), (409, Some(Json::string(reason))))
    }
    assert_eq(stub.clicks, { "s1": 0 })
    // The button alone is under the point, then the list scrolled over it.
    let point : Json = { "kind": "click", "x": 0.5, "y": 0.5 }
    for semantic in ["go", "list"] {
      let (code, record) = acted(point)
      guard record is Object({ "action": Object(action), .. }) else {
        fail(record.stringify())
      }
      assert_eq(
        (code, action.get("semanticId")),
        (200, Some(Json::string(semantic))),
      )
      for _ in 0..<2 {
        ignore(acted({ "kind": "scroll", "semanticId": "list", "dy": 1 }))
      }
    }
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
    let rows = listed_targets(url, "/live/targets")
    let available = [
      for key, row in rows if row is Object(r) &&
      r.get("available") is Some(True) => key
    ]
    assert_eq(available, ["macos/mac", "ios/ipad"])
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
  guard listed is Object(l) &&
    l.get("apps") is Some([Object(app)]) &&
    app.get("targets") is Some(Array(targets)) else {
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
    ignore(show_demo(stub, db + ".app"))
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
    assert_eq((r.get("checkout"), r.get("reason")), (None, None))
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
/// Holds the frame `frame` of the session, and answers its id.
async fn hold_frame(
  url : String,
  id : String,
  token : String,
  frame : Int32,
) -> String {
  let (code, held) = live_call(url, token, "/live/\{id}/hold", body={
    "frame": frame,
  })
  assert_eq(code, 200, msg=held.stringify())
  said(held, ["held"])
}

///|
async test "a frame held is filed as it was marked, though the app moved on, its session closed and the server was swapped since" {
  with_live((url, db, stub) => {
    ignore(show_demo(stub, db + ".app"))
    let (a, token) = open_live(url)
    // A frame the app has left cannot be held.
    let (moved, why) = live_call(url, token, "/live/\{a}/hold", body={
      "frame": 7,
    })
    assert_eq((moved, said(why, ["reason"])), (409, "frame-changed"))
    let held = hold_frame(url, a, token, 1)
    let dropped = hold_frame(url, a, token, 1)
    // Holding makes no version.
    assert_eq(kept_notes(db), ([], []))
    ignore(
      live_call(url, token, "/live/\{a}/act", body={
        "kind": "click",
        "semanticId": "go",
      }),
    )
    ignore(live_call(url, token, "/live/\{a}/close", body={}))
    // Another server on the same store, with no session, has it still.
    serve(db, { "/index.html": b"Moonlight" }, app => {
      let listener = @moonback.listen(host="127.0.0.1", port=0)
      @async.with_task_group(group => {
        group.spawn_bg(no_wait=true, () => app.serve(listener))
        let next = "http://\{listener.local_addr()}"
        let context = live_call(next, "", "/held/\{held}/context", body={
          "marks": [{ "x": 0.5, "y": 0.5, "width": 0, "height": 0, "text": "" }],
        })
        assert_eq(context.0, 200, msg=context.1.stringify())
        assert_true(said(context.1, ["markdown"]).contains("Project: Demo"))
        // Its notes are filed on the version the context made of it.
        let (sent, receipt) = live_call(next, "", "/held/\{held}/annotate", body={
          "notes": [{ "x": 0.25, "y": 0.5, "text": "Lift", "token": "t1" }],
        })
        assert_eq(sent, 200, msg=receipt.stringify())
        let (versions, notes) = kept_notes(db)
        assert_eq(versions, ["1 Demo Demo start"])
        assert_eq(notes, ["1 0.25,0.5 0×0 Lift"])
        // One let go is gone, and an id names no other file.
        ignore(live_call(next, "", "/held/\{dropped}/release", body={}))
        for id in [dropped, "..%2Freviews", "x"] {
          let (code, _) = live_call(next, "", "/held/\{id}/annotate", body={
            "notes": [],
          })
          assert_eq(code, 404, msg=id)
        }
        // The owner's alone, it waits for the owner's sign-in.
        guard @service.held(db, held) is Some(frame) else { fail("held") }
        @service.keep_held(db, "a1", { ..frame, role: @live.Owner, })
        let (refused, why) = live_call(next, "", "/held/a1/annotate", body={
          "notes": [],
        })
        assert_eq(refused, 403)
        assert_true(said(why, ["error"]).contains("登录"))
      })
    })
  })
}

///|
async test "at most 64 frames are held, the oldest let go first" {
  with_live((url, db, stub) => {
    stub.app = app_named("Demo")
    let (a, token) = open_live(url)
    let first = hold_frame(url, a, token, 1)
    guard @service.held(db, first) is Some(frame) else { fail("held") }
    // Two of one millisecond have no order between them.
    @async.sleep(2)
    let second = @service.hold(db, frame)
    @async.sleep(2)
    for _ in 0..<63 {
      ignore(@service.hold(db, frame))
    }
    assert_true(@service.held(db, first) is None)
    assert_true(@service.held(db, second) is Some(_))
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
/// Has the provider show the app Demo, its repository made at `root`: the
/// commit there.
async fn show_demo(stub : Stub, root : String) -> String {
  stub.app = {
    "project": "Demo",
    "origin": "https://example.invalid/demo.git",
    "root": root,
  }
  app_repository(root)
}

///|
async test "a box selection copies a context an agent finds its way from, and its image command draws the box" {
  with_live((url, db, stub) => {
    @scratch.with_dir("context", dir => {
      let dir = @fs.realpath(dir)
      let root = dir + "/demo"
      let commit = show_demo(stub, root)
      // The provider's verified origin must replace the previous one.
      // The copied context reads the project's stored root and commit.
      let store = @db.open(db, migrations=@core.migrations)
      store.write(dry_run=false, tx => {
        tx.execute(
          "INSERT INTO sources(project,root,origin) VALUES('Demo',?,'example.invalid/old')",
          [Text(dir + "/old")],
        )
      })
      |> ignore
      store.close()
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
      let forward = ["forward", d.to_string(), "Lift the title", "--db", db]
      let (code, out, err) = run(forward, exe~)
      assert_eq((code, err), (0, ""))
      assert_eq(@json.parse(out), { "discussion": d, "annotation": 2 })
      let (code, task, err) = run([..forward, "--plan"], exe~)
      assert_eq((code, err), (0, ""))
      assert_true(task.has_prefix("=== moonlight-2\n"), msg=task)
      assert_true(task.contains("moonlight handle 2 OUTCOME"))
    })
  })
}

///|
/// The pid a shell script prints.
async fn pid_of(script : String) -> Double {
  let ran = @process.run("/bin/sh", ["-c", script], stdout=Collect)
  @json.from_json(@json.parse(ran.stdout_text()))
}

///|
/// Writes the registry file at `path` of a stub at `url`, the process `pid`,
/// with `fields` beside or in place of what every one says.
async fn register_stub(
  path : String,
  url : String,
  pid : Double,
  fields : Map[String, Json],
) -> Unit {
  let file : Map[String, Json] = {
    "url": Json::string(url),
    "pid": Json::number(pid),
    "profile": "1.3",
    "provider": "stub",
    "runtimes": [],
    "started": "2026-12-15T00:00:00Z",
  }
  for key, value in fields {
    file[key] = value
  }
  @fs.write_text(path, Json::object(file).stringify())
}

///|
async test "the registry leads only to a loopback provider whose process runs and whose status agrees, and one that leaves ends its sessions" {
  @scratch.with_dir("registry", dir => {
    let stub = stub_provider(stub_of())
    defer stub.close()
    let upstream = @moonback.listen(host="127.0.0.1", port=0)
    let url = "http://\{upstream.local_addr()}"
    // This process's pid, and one whose process has ended.
    let (runs, gone) = (pid_of("echo $PPID"), pid_of("echo $$"))
    let register = async fn(fields : Map[String, Json], name : String) -> Unit {
      register_stub("\{dir}/\{name}", url, runs, fields)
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
      // Another process registered at its port is another provider: the
      // sessions of the one before end.
      let other = pid_of("sleep 60 >/dev/null 2>&1 & echo $!")
      let old = sessions.open(Agent)
      register({ "pid": Json::number(other) }, "one.json")
      assert_true(connected(sessions))
      assert_true(sessions.find(old.id, old.token) is None)
      ignore(pid_of("kill \{other.to_int()}; echo 0"))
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

///|
/// The app `project` as a provider names it, its source under /apps.
fn app_named(project : String, root~ : String = "/apps/\{project}") -> Json {
  { "project": project, "origin": "file://\{root}", "root": root }
}

///|
/// Moonlight serving the stubs the registry leads to, each registered with
/// what its file says beside its url, in that order, for `body` to call; the
/// registry's directory and a new look at it are given too.
async fn with_registered(
  stubs : Array[(Stub, Map[String, Json])],
  body : async (String, String, async () -> Unit) -> Unit,
) -> Unit {
  @scratch.with_dir("apps", dir => {
    with_store(db => {
      @async.with_task_group(group => {
        let runs = pid_of("echo $PPID")
        for i, stub in stubs {
          let provider = stub_provider(stub.0)
          let upstream = @moonback.listen(host="127.0.0.1", port=0)
          register_stub(
            "\{dir}/\{i}.json",
            "http://\{upstream.local_addr()}",
            runs,
            stub.1,
          )
          group.spawn_bg(no_wait=true, () => provider.serve(upstream))
        }
        let sessions = @live.Sessions::new([])
        sessions.discover(dir)
        serve(db, { "/index.html": b"Moonlight" }, sessions~, app => {
          let listener = @moonback.listen(host="127.0.0.1", port=0)
          @async.with_task_group(inner => {
            inner.spawn_bg(no_wait=true, () => app.serve(listener))
            body("http://\{listener.local_addr()}", dir, () => {
              sessions.discover(dir)
            })
          })
        })
      })
    })
  })
}

///|
/// The iPhone, where its owner accepts an iOS app on a Mac.
let accepting_iphone : Json = {
  "platform": "ios",
  "deviceFamily": "iphone",
  "accept": ["device", "compatibility"],
}

///|
let the_mac : Json = { "platform": "macos", "deviceFamily": "mac" }

///|
/// The text `json` holds at `path`, "" when it holds none.
fn said(json : Json, path : Array[String]) -> String {
  let mut at = json
  for key in path {
    at = match at {
      Object(o) => o.get(key).unwrap_or(Json::null())
      _ => Json::null()
    }
  }
  match at {
    String(s) => s
    _ => ""
  }
}

///|
/// Each app `/live/targets` lists with compatibility accepted: its name and
/// the targets it can be opened for.
async fn listed_apps(url : String) -> Array[(String, Array[String])] {
  let (_, listed) = live_call(url, "", "/live/targets?accept=compatibility")
  guard listed is Object(l) && l.get("apps") is Some(Array(apps)) else {
    fail(listed.stringify())
  }
  apps.map(app => {
    let targets = match app {
      Object(a) if a.get("targets") is Some(Array(rows)) =>
        rows
        .filter(t => t is Object(r) && r.get("available") is Some(True))
        .map(t => said(t, ["key"]))
      _ => []
    }
    (said(app, ["name"]), targets)
  })
}

///|
async test "each of two apps that serve the iPhone opens by its name, whichever registered first, and none opens unnamed" {
  for order in [["Tea", "Bean"], ["Bean", "Tea"]] {
    let shots = { "Tea": png, "Bean": stale_png }
    let stubs = order.map(name => {
      let app = app_named(name)
      let stub = stub_of(app~, runtimes=[on_compatible], shot=shots[name])
      (stub, { "app": app })
    })
    with_registered(stubs, (url, _, _) => {
      assert_eq(listed_apps(url), [
        ("Bean", ["ios/iphone"]),
        ("Tea", ["ios/iphone"]),
      ])
      for name in order {
        let (code, opened) = live_call(url, "", "/live", body={
          "app": name,
          "target": accepting_iphone,
        })
        assert_eq(code, 200, msg=opened.stringify())
        let (id, token) = (said(opened, ["id"]), said(opened, ["token"]))
        let (_, state) = live_call(url, token, "/live/\{id}/state")
        for answer in [opened, state] {
          assert_eq(said(answer, ["app", "name"]), name)
        }
        let (_, frame) = @http.get(url + "/live/\{id}/frame", headers={
          "X-Moonlight-Live": token,
        })
        assert_eq(frame.binary(), shots[name])
      }
      // Named by none, or by one that does not run, nothing opens, and the
      // answer lists the choices.
      let unnamed : Array[(Json, String)] = [
        ({ "target": accepting_iphone }, "app-ambiguous"),
        ({}, "app-ambiguous"),
        ({ "app": "Pantry", "target": accepting_iphone }, "app-unavailable"),
      ]
      for asked in unnamed {
        let (code, answer) = live_call(url, "", "/live", body=asked.0)
        let message = said(answer, ["error"])
        assert_eq((code, said(answer, ["reason"])), (409, asked.1))
        assert_true(
          message.contains("Bean") && message.contains("Tea"),
          msg=message,
        )
      }
      let (code, answer) = live_call(url, "", "/live", body={ "app": 3 })
      assert_eq((code, said(answer, ["code"])), (409, "invalid argument"))
    })
  }
}

///|
async test "an app's iOS and macOS endpoints are one app with three targets, and a target it lacks is refused with those it has" {
  let tea = app_named("Tea")
  let bean = app_named("Bean")
  with_registered(
    [
      // The iOS endpoint of a package that is no project names no app: its
      // package's other endpoint does.
      (
        stub_of(runtimes=[on_compatible, on_compatible_pad]),
        { "package": "/apps/Tea" },
      ),
      (
        stub_of(app=tea, runtimes=[on_mac]),
        { "app": tea, "package": "/apps/Tea" },
      ),
      (stub_of(app=bean, runtimes=[on_compatible]), { "app": bean }),
      (stub_of(runtimes=[on_compatible]), { "package": "/apps/loose" }),
    ],
    (url, dir, look) => {
      assert_eq(listed_apps(url), [
        ("/apps/loose", ["ios/iphone"]),
        ("Bean", ["ios/iphone"]),
        ("Tea", ["ios/iphone", "ipados/ipad", "macos/mac"]),
      ])
      // Only Tea serves the Mac, so it needs no name; Bean never does, and
      // Tea never stands in.
      let (code, mac) = live_call(url, "", "/live", body={ "target": the_mac })
      assert_eq((code, said(mac, ["app", "name"])), (200, "Tea"))
      let (refused, why) = live_call(url, "", "/live", body={
        "app": "Bean",
        "target": the_mac,
      })
      assert_eq((refused, said(why, ["reason"])), (409, "target-unavailable"))
      let message = said(why, ["error"])
      assert_true(message.has_prefix("Bean "), msg=message)
      assert_true(
        message.contains("兼容模式（不是真机）"),
        msg=message,
      )
      assert_false(message.contains("Mac 真机"), msg=message)
      let (opened, loose) = live_call(url, "", "/live", body={
        "app": "/apps/loose",
        "target": accepting_iphone,
      })
      assert_eq((opened, said(loose, ["app", "name"])), (200, "/apps/loose"))
      // The list follows an app that leaves, and the iOS endpoint keeps the
      // name its package's other endpoint gave it.
      @fs.remove("\{dir}/1.json")
      @fs.remove("\{dir}/2.json")
      look()
      assert_eq(listed_apps(url), [
        ("/apps/loose", ["ios/iphone"]),
        ("Tea", ["ios/iphone", "ipados/ipad"]),
      ])
    },
  )
}

///|
async test "the owner alone is answered every app's scenes, read without a session of theirs" {
  let stubs = ["Tea", "Bean"].map(name => {
    let app = app_named(name)
    (stub_of(app~, runtimes=[on_mac]), { "app": app })
  })
  with_registered(stubs, (url, dir, _) => {
    let (code, _) = live_call(url, "", "/live/scenes")
    assert_eq(code, 403)
    let sessions = @live.Sessions::new([])
    sessions.discover(dir)
    let scenes = @wire.scenes_of(sessions.scenes())
    assert_eq(scenes.map(a => (a.app, a.scenes.map(s => s.title))), [
      ("Bean (/apps/Bean)", ["Demo start"]),
      ("Tea (/apps/Tea)", ["Demo start"]),
    ])
    assert_true(sessions.map.is_empty())
  })
}

///|
async test "two sources of one project are two apps, each told by its source" {
  let here = app_named("Tea", root="/here/tea")
  let there = app_named("Tea", root="/there/tea")
  with_registered(
    [here, there].map(app => (stub_of(app~, runtimes=[on_mac]), { "app": app })),
    (url, _, _) => {
      assert_eq(listed_apps(url), [
        ("Tea (/here/tea)", ["macos/mac"]),
        ("Tea (/there/tea)", ["macos/mac"]),
      ])
      let (code, answer) = live_call(url, "", "/live", body={
        "app": "Tea",
        "target": the_mac,
      })
      assert_eq((code, said(answer, ["reason"])), (409, "app-ambiguous"))
      let message = said(answer, ["error"])
      assert_true(message.contains("不止一个 App 叫 Tea"), msg=message)
      assert_true(message.contains("Tea (/there/tea)"), msg=message)
      let (_, opened) = live_call(url, "", "/live", body={
        "app": "Tea (/there/tea)",
        "target": the_mac,
      })
      assert_eq(said(opened, ["app", "name"]), "Tea (/there/tea)")
    },
  )
}

///|
async test "a session whose provider comes to show another app is refused, not followed, when it reconnects" {
  with_live((url, _, stub) => {
    stub.app = app_named("Tea")
    let (id, token) = open_live(url)
    let state = () => live_call(url, token, "/live/\{id}/state")
    assert_eq(said(state().1, ["app", "name"]), "Tea")
    // The provider started again on its port, its sessions gone.
    stub.lost = true
    let (_, again) = state()
    assert_eq(said(again, ["app", "name"]), "Tea", msg=again.stringify())
    stub.lost = true
    stub.app = app_named("Bean")
    let (code, answer) = state()
    assert_eq((code, said(answer, ["reason"])), (409, "app-changed"))
    let message = said(answer, ["error"])
    assert_true(
      message.contains("Tea") && message.contains("Bean"),
      msg=message,
    )
  })
}

///|
test "a variant is named by its id, or by its label where it has none" {
  assert_eq(
    @review.variant_key({ "id": "iphone-es", "locale": "es" }),
    "iphone-es",
  )
  assert_eq(
    @review.variant_key({ "locale": "es", "width": 393, "height": 852 }),
    "es 393×852",
  )
}

///|
async test "a place is found among the registered apps, whatever port each is at, and a name none has is refused with those there are" {
  let tea = app_named("Tea")
  let bean = app_named("Bean")
  with_registered(
    [
      (stub_of(app=tea, runtimes=[on_mac]), { "app": tea }),
      (stub_of(app=tea, runtimes=[on_compatible]), { "app": tea }),
      (stub_of(app=bean, runtimes=[on_mac]), { "app": bean }),
    ],
    (_, dir, _) => {
      let ask = async fn(
        app : String,
        target : String,
        scenario : String,
        variant : String,
      ) -> Result[@wire.Place, String] {
        let sessions = @live.Sessions::new([])
        sessions.discover(dir)
        let place = sessions.place(app~, target~, scenario~, variant~) catch {
          Failed(message~, ..) => return Err(message)
        }
        // The session that listed the scenes is gone.
        assert_true(sessions.map.is_empty())
        Ok(place)
      }
      let place : @wire.Place = {
        app: "Tea (/apps/Tea)",
        target: "ios/iphone",
        scenario: "demo",
        variant: "en light 1×1",
      }
      // Served by the Mac in compatibility mode, as 现场 offers it; what has
      // one choice alone needs no name.
      assert_eq(ask("Tea", "ios/iphone", "demo", "en light 1×1"), Ok(place))
      // The link opens it on the owner's localhost at the port given, and
      // names the scene as found; a name none has is refused with the
      // choices.
      let link = async fn(app : String) -> @core.Answer {
        link_command(
          registry=dir,
          app~,
          target="ios/iphone",
          scenario="demo",
          variant="",
          port="47127",
        )
      }
      guard link("Tea") is Receipt(body~) else { fail("no link") }
      assert_eq(@json.parse(body), {
        "url": "http://localhost:47127/\{place.fragment()}",
        "app": place.app,
        "target": place.target,
        "scenario": place.scenario,
        "variant": place.variant,
      })
      guard link("Leaf") is Refused(faults=[{ code: NoScene, fix, .. }], ..) else {
        fail("Leaf was linked")
      }
      assert_eq(fix, "run it again with one of those the message lists")
      assert_eq(
        ask("Tea (/apps/Tea)", "macos/mac", "", ""),
        Ok({ ..place, target: "macos/mac", }),
      )
      for
        case in [
          (("Leaf", "", "", ""), "There are: Bean, Tea"),
          (("Tea", "", "", ""), "It has: ios/iphone, macos/mac"),
          (("Bean", "ios/iphone", "", ""), "It has: macos/mac"),
          (("Bean", "", "list", ""), "It has: demo (Demo start)"),
          (("Bean", "", "", "fr"), "It has: en light 1×1"),
        ] {
        let ((app, target, scenario, variant), listed) = case
        guard ask(app, target, scenario, variant) is Err(why) else {
          fail("\{app} was found")
        }
        assert_true(why.has_suffix(listed), msg=why)
      }
    },
  )
}

///|
async test "a variant that has an id is found by its label too, and its place names the id" {
  let fig = app_named("Fig")
  let variants : Array[Json] = [
    { "id": "fig-es", "locale": "es" },
    { "id": "fig-en", "locale": "en" },
  ]
  let stub = stub_of(app=fig, runtimes=[on_mac], variants~)
  with_registered([(stub, { "app": fig })], (_, dir, _) => {
    let sessions = @live.Sessions::new([])
    sessions.discover(dir)
    for named in ["fig-en", "en · fig-en"] {
      let place = sessions.place(
        app="Fig",
        target="",
        scenario="",
        variant=named,
      )
      assert_eq(place.variant, "fig-en")
    }
  })
}

///|
async test "a place with no app registered is refused as having no provider, which the link's fix is to start" {
  let answer = link_command(
    registry="/nonexistent/moonlight-protocol/providers",
    app="Tea",
    target="",
    scenario="",
    variant="",
    port="47127",
  )
  guard answer is Refused(faults=[{ code: NoScene, fix, .. }], ..) else {
    fail("not refused no_scene")
  }
  assert_eq(fix, "start the app's provider, then run it again")
  assert_eq(answer.exit_code().get(), 10)
}

///|
async test "a link is refused for a port no address can have" {
  for port in ["0", "65536", "http"] {
    let answer = link_command(
      registry="/nonexistent/moonlight-protocol/providers",
      app="Tea",
      target="",
      scenario="",
      variant="",
      port~,
    )
    assert_eq(answer.exit_code().get(), 2, msg=port)
  }
}
