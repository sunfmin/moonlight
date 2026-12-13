///|
/// A provider of the profile reduced to what these tests read: each session
/// one scene with one button, and the clicks each session received.
async fn stub_provider(clicks : Map[String, Int32]) -> @moonback.App {
  let png = @base64.decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgiPgPAAGzAVj4UtvuAAAAAElFTkSuQmCC",
  )
  let mut next = 0
  let value = (json : Json) => {
    let wrapped : Json = { "value": json }
    wrapped
  }
  @moonback.App(ctx => {
    ctx.post("/session", (_, res) => {
      next += 1
      clicks["s\{next}"] = 0
      res.send_json(value({ "sessionId": "s\{next}", "capabilities": {} }))
    })
    let state = (id : String) => {
      let json : Json = {
        "provider": "stub",
        "session": id,
        "scenario": "demo",
        "variant": {
          "locale": "en",
          "appearance": "light",
          "width": 1,
          "height": 1,
        },
        "generation": 1,
        "revision": clicks.get(id).unwrap_or(0),
        "frame": clicks.get(id).unwrap_or(0) + 1,
      }
      json
    }
    ctx.get("/session/:id/moonlight/state", (req, res) => {
      res.send_json(value(state(req.params["id"].to_owned())))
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
          ],
        }),
      )
    })
    ctx.get("/session/:id/screenshot", (_, res) => {
      res.send_json(value(Json::string(@base64.encode(png))))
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
async fn with_live(
  body : async (String, String, Map[String, Int32]) -> Unit,
) -> Unit {
  with_store(db => {
    let clicks : Map[String, Int32] = Map([])
    let stub = stub_provider(clicks)
    defer stub.close()
    let upstream = @moonback.listen(host="127.0.0.1", port=0)
    let provider = @live.Provider::new("http://\{upstream.local_addr()}")
    serve(db, { "/index.html": b"Moonlight" }, provider~, app => {
      let listener = @moonback.listen(host="127.0.0.1", port=0)
      @async.with_task_group(group => {
        group.spawn_bg(no_wait=true, () => stub.serve(upstream))
        group.spawn_bg(no_wait=true, () => app.serve(listener))
        body("http://\{listener.local_addr()}", db, clicks)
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
  with_live((url, _, clicks) => {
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
    assert_eq(clicks, { "s1": 1, "s2": 0 })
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
