///|
/// The owner's sign-ins of this `moonlight serve`: the nonces handed out,
/// each good once, and the cookies of signed-in browsers. Nothing is stored.
priv struct Owners {
  nonces : Map[String, Bool]
  cookies : Map[String, Bool]
}

///|
/// Whether `req` comes from a browser the owner signed in with their passkey.
fn Owners::signed_in(self : Owners, req : @moonback.Request) -> Bool {
  match req.cookie().get("moonlight_owner") {
    Some(cookie) => self.cookies.contains(cookie)
    None => false
  }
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
/// The live routes, on the loopback providers `serve --provider` names.
/// Each forwards one command of the profile for one session, and only for
/// the holder of that session's token; an owner's session also needs the
/// owner's signed-in browser. No route forwards a URL or a command a caller
/// names (ADR 0003).
fn live_routes(
  ctx : @moonback.ModuleContext,
  db : String,
  sessions : @live.Sessions,
  owners : Owners,
) -> Unit raise {
  // What the owner signs to sign in: a nonce, good once, for the
  // enrolled passkey to sign as a verdict's statement is signed.
  ctx.post("/owner/nonce", (req, res) => {
    guard req.headers.get("x-moonlight") == Some("owner") else {
      return res.send_void(status=403)
    }
    let state = @service.owner_state(db) catch { _ => Json::null() }
    guard state is Object(s) &&
      s.get("owner") is Some(Object(owner)) &&
      owner.get("credential") is Some(credential) else {
      return res.send_json({ "error": "请先登记主人" }, status=409)
    }
    let nonce = @live.token()
    owners.nonces[nonce] = true
    let statement = @service.sign_in_statement(nonce)
    res.send_json(
      {
        "nonce": nonce,
        "statement": statement,
        "challenge": @service.challenge(statement),
        "credential": credential,
      },
      headers={ "Cache-Control": "no-store" },
    )
  })
  ctx.post("/owner/session", (req, res) => {
    guard req.headers.get("x-moonlight") == Some("owner") else {
      return res.send_void(status=403)
    }
    let body = req.body.json() catch { _ => return res.send_void(status=400) }
    guard body is Object(o) &&
      o.get("nonce") is Some(String(nonce)) &&
      owners.nonces.contains(nonce) else {
      return res.send_void(status=409)
    }
    owners.nonces.remove(nonce)
    guard @service.attests(db, @service.sign_in_statement(nonce), body) else {
      return res.send_void(status=409)
    }
    let cookie = @live.token()
    owners.cookies[cookie] = true
    res.send_json({ "signed_in": true }, headers={
      "Set-Cookie": "moonlight_owner=\{cookie}; HttpOnly; SameSite=Strict; Path=/",
      "Cache-Control": "no-store",
    })
  })
  // The targets a session can be opened for, and the runtimes behind them.
  ctx.get("/live/targets", (_, res) => {
    res.send_json(sessions.targets(), headers={ "Cache-Control": "no-store" })
  })
  // The owner chooses among every session; an agent knows only its own.
  ctx.get("/live", (req, res) => {
    guard owners.signed_in(req) else { return res.send_void(status=403) }
    res.send_json(sessions.list(), headers={ "Cache-Control": "no-store" })
  })
  ctx.post("/live", (req, res) => {
    guard req.headers.get("x-moonlight") == Some("live") else {
      return res.send_void(status=403)
    }
    let role : @live.Role = if owners.signed_in(req) { Owner } else { Agent }
    // The target the session is bound to, `{"platform", "deviceFamily"}`,
    // or none (ADR 0007).
    let body = req.body.json() catch { _ => Json::null() }
    let target = match body {
      Object(o) => o.get("target").unwrap_or(Json::null())
      _ => Json::null()
    }
    let session = sessions.open(role, target~) catch {
      error => return failed(res, error)
    }
    res.send_json(
      {
        "id": session.id,
        "token": session.token,
        "target": session.target,
        "runtime": session.runtime,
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
      Some(session) if session.role == Agent || owners.signed_in(req) =>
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
    owner_reply(
      res,
      @service.capture(db, project, screen, png, state, digest~, latest~),
    )
  })
}
