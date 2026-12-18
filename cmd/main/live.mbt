///|
/// The owner's sign-in cookie `req` carries, if any.
fn owner_cookie(req : @moonback.Request) -> String? {
  req.cookie().get("moonlight_owner")
}

///|
/// A live command's failure, for the browser to say: never a path.
async fn failed(res : @moonback.Responder, error : @live.Failed) -> Unit {
  let Failed(code~, reason~, message~) = error
  res.send_json(
    { "error": message, "code": code, "reason": reason },
    status=409,
    headers={ "Cache-Control": "no-store" },
  )
}

///|
/// The live routes, on the loopback providers `sessions` has, given or found.
/// Each forwards one command of the profile for one session, and only for
/// the holder of that session's token; an owner's session also needs the
/// owner's signed-in browser. No route forwards a URL or a command a caller
/// names (ADR 0003).
fn live_routes(
  ctx : @moonback.ModuleContext,
  db : String,
  sessions : @live.Sessions,
  sign_ins : @service.SignIns,
) -> Unit raise {
  // What the owner signs to sign in: a nonce, good once, for the
  // enrolled passkey to sign as a verdict's statement is signed.
  ctx.post("/owner/nonce", (req, res) => {
    guard req.headers.get("x-moonlight") == Some("owner") else {
      return res.send_void(status=403)
    }
    render(res, sign_ins.issue(db))
  })
  ctx.post("/owner/session", (req, res) => {
    guard req.headers.get("x-moonlight") == Some("owner") else {
      return res.send_void(status=403)
    }
    let body = req.body.json() catch { _ => return res.send_void(status=400) }
    let cookie = match sign_ins.redeem(db, body) {
      Ok(cookie) => cookie
      Err(refusal) => return render(res, refusal)
    }
    res.send_json({ "signed_in": true }, headers={
      "Set-Cookie": "moonlight_owner=\{cookie}; HttpOnly; SameSite=Strict; Path=/",
      "Cache-Control": "no-store",
    })
  })
  // The apps a session can be opened on, each with its targets, and the
  // runtimes behind them.
  // `?accept=compatibility` opts in to a target served in compatibility
  // mode where no device serves it; without it, device only.
  ctx.get("/live/targets", (req, res) => {
    let accept = req.query().get_all("accept").iter().to_array()
    res.send_json(sessions.targets(accept~), headers={
      "Cache-Control": "no-store",
    })
  })
  // The owner chooses among every session; an agent knows only its own.
  ctx.get("/live", (req, res) => {
    guard sign_ins.role(owner_cookie(req)) == Owner else {
      return res.send_void(status=403)
    }
    res.send_json(sessions.list(), headers={ "Cache-Control": "no-store" })
  })
  // The scenes of every app, for the owner's search: it opens sessions.
  ctx.get("/live/scenes", (req, res) => {
    guard sign_ins.role(owner_cookie(req)) == Owner else {
      return res.send_void(status=403)
    }
    res.send_json(sessions.scenes(), headers={ "Cache-Control": "no-store" })
  })
  ctx.post("/live", (req, res) => {
    guard req.headers.get("x-moonlight") == Some("live") else {
      return res.send_void(status=403)
    }
    let role = sign_ins.role(owner_cookie(req))
    // The target the session is bound to, `{"platform", "deviceFamily"}`,
    // or none (ADR 0007), the app it is opened on, its name or id (ADR
    // 0016), and where it starts, `scenario` and `variant` (ADR 0017).
    let body = req.body.json() catch { _ => Json::null() }
    let asked = (key : String) => {
      match body {
        Object(o) => o.get(key).unwrap_or(Json::null())
        _ => Json::null()
      }
    }
    let app = match body {
      Object({ "app"? : Some(String(app)), .. }) => app
      Object({ "app"? : None | Some(Null), .. }) => ""
      Object(_) =>
        return failed(
          res,
          Failed(
            code="invalid argument",
            reason="",
            message="app 是 /live/targets 里一个 App 的 name 或 id",
          ),
        )
      _ => ""
    }
    let session = sessions.open(
      role,
      app~,
      target=asked("target"),
      scenario=if asked("scenario") is String(id) { id } else { "" },
      variant=asked("variant"),
    ) catch {
      error => return failed(res, error)
    }
    res.send_json(
      {
        "id": session.id,
        "token": session.token,
        "target": session.target,
        "runtime": session.runtime,
        "app": sessions.app(session),
        "role": if role == Owner {
          "owner"
        } else {
          "agent"
        },
      },
      headers={ "Cache-Control": "no-store" },
    )
  })
  let find = (req : @moonback.Request) => {
    let token = req.headers.get("x-moonlight-live").map(t => t.to_owned())
    match sessions.find(req.params["id"].to_owned(), token.unwrap_or("")) {
      Some(session) if sign_ins.admits(session.role, owner_cookie(req)) =>
        Some(session)
      _ => None
    }
  }
  let read = (
    path : String,
    answer : async (@live.Session) -> Json raise @live.Failed,
  ) => {
    ctx.get(path, (req, res) => {
      guard find(req) is Some(session) else { return res.send_void(status=404) }
      let json = answer(session) catch { error => return failed(res, error) }
      res.send_json(json, headers={ "Cache-Control": "no-store" })
    })
  }
  let write = (
    path : String,
    answer : async (@live.Session, Json) -> Json raise @live.Failed,
  ) => {
    ctx.post(path, (req, res) => {
      guard req.headers.get("x-moonlight") == Some("live") else {
        return res.send_void(status=403)
      }
      guard find(req) is Some(session) else { return res.send_void(status=404) }
      let body = req.body.json() catch { _ => Json::object(Map([])) }
      let json = answer(session, body) catch {
        error => return failed(res, error)
      }
      res.send_json(json, headers={ "Cache-Control": "no-store" })
    })
  }
  read("/live/:id/state", s => sessions.state(s))
  read("/live/:id/scenarios", s => sessions.scenarios(s))
  read("/live/:id/inspect", s => sessions.inspect(s))
  read("/live/:id/recording", s => s.recording())
  write("/live/:id/select", (s, body) => sessions.scene(s, "select", body))
  write("/live/:id/reset", (s, body) => sessions.scene(s, "reset", body))
  write("/live/:id/reload", (s, body) => sessions.scene(s, "reload", body))
  write("/live/:id/act", (s, body) => sessions.act(s, body))
  write("/live/:id/close", (s, _) => {
    sessions.close(s)
    { "closed": true }
  })
  // The frame is the provider's, shown and never kept.
  ctx.get("/live/:id/frame", (req, res) => {
    guard find(req) is Some(session) else { return res.send_void(status=404) }
    let (png, state) = sessions.frame(session) catch {
      error => return failed(res, error)
    }
    let frame = match state {
      Object(s) if s.get("frame") is Some(Number(n, ..)) =>
        n.to_int().to_string()
      _ => ""
    }
    let writer = res.respond(headers={
      "Content-Type": "image/png",
      "Cache-Control": "no-store",
      "X-Moonlight-Frame": frame,
    })
    writer.write(png)
  })
  // A deliberate capture: the one way a frame becomes a version.
  ctx.post("/live/:id/capture", (req, res) => {
    guard req.headers.get("x-moonlight") == Some("live") else {
      return res.send_void(status=403)
    }
    guard find(req) is Some(session) else { return res.send_void(status=404) }
    let body = req.body.json() catch { _ => return res.send_void(status=400) }
    guard body is Object(o) &&
      o.get("project") is Some(String(project)) &&
      o.get("screen") is Some(String(screen)) else {
      return res.send_void(status=400)
    }
    let latest = session.latest
    let (png, state, digest) = sessions.capture(session) catch {
      error => return failed(res, error)
    }
    let capture : @core.Request = Capture(
      project~,
      screen~,
      png~,
      state=state.stringify(),
      digest~,
      latest=latest.stringify(),
    )
    render(res, @service.handle(capture, db~))
  })
  // Holds the frame the owner marks, `{"frame"}`, as it is now: what is made
  // on it can be sent though the app has moved on, or the session ended, since
  // (ADR 0018).
  write("/live/:id/hold", (s, body) => {
    guard body is Object({ "frame": Number(frame, ..), .. }) else {
      raise Failed(code="invalid argument", reason="", message="name the frame")
    }
    let frozen = sessions.freeze(s, frame.to_int())
    let id = @service.hold(db, frozen) catch {
      error =>
        raise Failed(
          code="unknown error",
          reason="",
          message="这一帧没能留下：\{error}",
        )
    }
    { "held": id }
  })
  let held = (
    path : String,
    answer : async (@live.Held, @moonback.Request, @moonback.Responder) -> Unit,
  ) => {
    ctx.post("/held/:id/" + path, (req, res) => {
      guard req.headers.get("x-moonlight") == Some("live") else {
        return res.send_void(status=403)
      }
      guard @service.held(db, req.params["id"].to_owned()) is Some(frame) else {
        return res.send_void(status=404)
      }
      // The sign-in ended with the server before this one (ADR 0017).
      guard sign_ins.admits(frame.role, owner_cookie(req)) else {
        return res.send_json(
          { "error": "先用通行密钥登录，再发一次" },
          status=403,
        )
      }
      answer(frame, req, res)
    })
  }
  held("release", (_, req, res) => {
    @service.release(db, req.params["id"].to_owned())
    res.send_json({ "released": true }, headers={ "Cache-Control": "no-store" })
  })
  // What is made on a marked frame, posted as `{key: …}` of a frame held, or
  // as `{"frame", "version", key: …}` of the one a session shows (`version`
  // the live capture already made of it, none for none): the request `made`
  // asks of it, given the frame and what `key` holds.
  let on_frame = (
    path : String,
    key : String,
    made : (@core.Frozen, Json, Json) -> @core.Request,
  ) => {
    let file = async fn(
      frame : @live.Held,
      given : Json,
      res : @moonback.Responder,
      keep : async () -> Unit,
    ) -> Unit {
      let frozen : @core.Frozen = {
        project: frame.app.project,
        origin: frame.app.origin,
        root: frame.app.root,
        screen: frame.screen,
        png: frame.png,
        state: frame.state.stringify(),
        digest: frame.digest,
        latest: frame.latest.stringify(),
        version: frame.version,
      }
      let answer = @service.handle(made(frozen, given, frame.scene), db~)
      if answer is Receipt(body~) &&
        @wire.parsed(body) is Object({ "version": Number(v, ..), .. }) {
        frame.version = v.to_int()
        keep()
      }
      render(res, answer)
    }
    held(path, (frame, req, res) => {
      let body = req.body.json() catch { _ => return res.send_void(status=400) }
      guard body is Object(o) && o.get(key) is Some(given) else {
        return res.send_void(status=400)
      }
      // Captured once, whatever is made on it next.
      file(frame, given, res, () => {
        @service.keep_held(db, req.params["id"].to_owned(), frame)
      })
    })
    ctx.post("/live/:id/" + path, (req, res) => {
      guard req.headers.get("x-moonlight") == Some("live") else {
        return res.send_void(status=403)
      }
      guard find(req) is Some(session) else { return res.send_void(status=404) }
      let body = req.body.json() catch { _ => return res.send_void(status=400) }
      guard body is Object(o) &&
        o.get(key) is Some(given) &&
        o.get("frame") is Some(Number(number, ..)) else {
        return res.send_void(status=400)
      }
      let frame = sessions.freeze(session, number.to_int()) catch {
        error => return failed(res, error)
      }
      if o.get("version") is Some(Number(v, ..)) {
        frame.version = v.to_int()
      }
      file(frame, given, res, () => ())
    })
  }
  // The notes made on a frame, `"notes": [{"x", "y", "width", "height",
  // "text", "token"}]`: the frame becomes a live capture of the scene's title
  // under the app's project, and the notes are kept on it, in one submission
  // (ADR 0009, 0010).
  on_frame("annotate", "notes", (frame, notes, _) => {
    Annotate(frame~, notes=notes.stringify())
  })
  // A selection on a frame, `"marks": [{"x", "y", "width", "height",
  // "text"}]`, handed to the owner's own agent: the frame becomes a live
  // capture, a discussion is pinned to the selection, and the answer's
  // `markdown` is the context to copy (ADR 0010).
  on_frame("context", "marks", (frame, marks, scene) => {
    Context(frame~, marks=marks.stringify(), session=scene.stringify())
  })
}

///|
/// Answers `moonlight link`: the address that opens 现场 at the scene these
/// name, on the owner's `localhost`, found in the registry alone, the
/// providers' directory `registry` (ADR 0019).
async fn link_command(
  registry~ : String,
  app~ : String,
  target~ : String,
  scenario~ : String,
  variant~ : String,
  port~ : String,
) -> @core.Answer {
  let number : Int32 = @json.from_json(@json.parse(port)) catch { _ => 0 }
  guard number > 0 && number <= 65535 else {
    return @core.Answer::usage("port must be 1 to 65535")
  }
  let sessions = @live.Sessions::new([])
  sessions.discover(registry)
  let place = sessions.place(app~, target~, scenario~, variant~) catch {
    Failed(reason~, message~, ..) => {
      let fix = match reason {
        "no-provider" => "start the app's provider, then run it again"
        "unnamed" => "have the provider register the `app` it shows"
        _ if reason.has_prefix("no-") =>
          "run it again with one of those the message lists"
        _ => "get the app's provider to open a session, then run it again"
      }
      return @core.Answer::refuse(NoScene, message, fix)
    }
  }
  let body : Json = {
    "url": "http://localhost:\{number}/\{place.fragment()}",
    "app": place.app,
    "target": place.target,
    "scenario": place.scenario,
    "variant": place.variant,
  }
  Receipt(body=body.stringify())
}
