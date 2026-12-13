///|
/// Why a live command failed: the profile's WebDriver error code and, for
/// a scene outcome, its `data.reason` (`stale-generation`, `missing-target`
/// …), as the provider answered them, or Moonlight's own for a provider it
/// cannot reach.
pub(all) suberror Failed {
  Failed(code~ : String, reason~ : String, message~ : String)
}

///|
/// The profile version Moonlight asks for: any 1.x a provider serves.
pub let profile : String = "1"

///|
/// A provider of the Moonlight Protocol profile, reached on loopback only:
/// Moonlight forwards the profile's commands to it and nothing else, never
/// a URL a browser names.
pub struct Provider {
  base : String
}

///|
/// The provider at `url`: `http://127.0.0.1:<port>` or
/// `http://localhost:<port>`, with no path, else refused.
pub fn Provider::new(url : String) -> Provider raise Failed {
  let rest = match url.trim_end(chars="/") {
    s if s.strip_prefix("http://127.0.0.1:") is Some(r) => r
    s if s.strip_prefix("http://localhost:") is Some(r) => r
    _ =>
      raise Failed(
        code="invalid argument",
        reason="not-loopback",
        message="the provider must listen on http://127.0.0.1:<port>",
      )
  }
  guard rest.length() > 0 && rest.iter().all(c => c >= '0' && c <= '9') else {
    raise Failed(
      code="invalid argument",
      reason="not-loopback",
      message="the provider must listen on http://127.0.0.1:<port>",
    )
  }
  { base: "http://127.0.0.1:\{rest}", }
}

///|
/// One command of the profile: its `value`, or its error raised.
async fn Provider::call(
  self : Provider,
  meth : @http.RequestMethod,
  path : String,
  body? : Json,
) -> Json raise Failed {
  let (_, answer) = try {
    if body is Some(json) {
      @http.request_json(meth, self.base + path, json, headers={
        "Content-Type": "application/json",
      })
    } else {
      @http.request_binary(meth, self.base + path, b"")
    }
  } catch {
    _ =>
      raise Failed(
        code="unreachable",
        reason="provider-unreachable",
        message="the provider at \{self.base} does not answer",
      )
  }
  let json = answer.json() catch {
    _ =>
      raise Failed(
        code="unknown error",
        reason="",
        message="the provider answered no JSON",
      )
  }
  guard json is Object(o) else {
    raise Failed(code="unknown error", reason="", message="no value")
  }
  match o.get("value") {
    Some(Object(v)) if v.get("error") is Some(String(code)) => {
      let reason = match v.get("data") {
        Some(Object(d)) if d.get("reason") is Some(String(r)) => r
        _ => ""
      }
      let message = match v.get("message") {
        Some(String(m)) => m
        _ => code
      }
      raise Failed(code~, reason~, message~)
    }
    Some(value) => value
    None => Json::null()
  }
}

///|
/// Who a live session belongs to. The owner's session and each agent's are
/// separate (ADR 0003): a token opens only its own session, and only the
/// owner's signed-in browser acts on the owner's.
#derive(Eq, Debug)
pub(all) enum Role {
  Owner
  Agent
}

///|
/// One live session: a session of the provider, the scenario and variant it
/// shows, and the actions done in it. Nothing of it is stored: a frame lives
/// until a capture makes it a version, and the actions until trot-cli takes
/// them.
pub struct Session {
  id : String
  token : String
  role : Role
  mut wire : String
  mut scenario : String
  mut variant : Json
  actions : Array[Json]
  /// Why the scene's state was lost, once, for the browser to say.
  mut lost : String
}

///|
/// Every live session of one `moonlight serve`, on its one provider.
pub struct Sessions {
  provider : Provider
  map : Map[String, Session]
  mut next : Int32
}

///|
pub fn Sessions::new(provider : Provider) -> Sessions {
  { provider, map: Map([]), next: 1, }
}

///|
/// Sixteen bytes of the system's randomness, hex: a session's token.
pub async fn token() -> String noraise {
  // The system always has /dev/urandom; without it no token is safe.
  let bytes = try {
    let file = @fs.open("/dev/urandom", mode=ReadOnly)
    defer file.close()
    file.read_exactly(16)
  } catch {
    _ => panic()
  }
  bytes.iter().map(b => b.to_hex()).join("")
}

///|
/// A new session of the provider for `role`, on the profile's version.
pub async fn Sessions::open(
  self : Sessions,
  role : Role,
) -> Session raise Failed {
  let id = "live-\{self.next}"
  self.next += 1
  let session = {
    id,
    token: token(),
    role,
    wire: "",
    scenario: "",
    variant: Json::null(),
    actions: [],
    lost: "",
  }
  self.connect(session)
  self.map[id] = session
  session
}

///|
/// Starts the provider session behind `session`, and selects what it showed
/// before when it is a reconnection.
async fn Sessions::connect(
  self : Sessions,
  session : Session,
) -> Unit raise Failed {
  let made = self.provider.call(Post, "/session", body={
    "capabilities": { "alwaysMatch": { "moonlight:profile": profile } },
  })
  guard made is Object(m) && m.get("sessionId") is Some(String(wire)) else {
    raise Failed(code="session not created", reason="", message="no session")
  }
  session.wire = wire
  if session.scenario != "" {
    ignore(
      self.provider.call(Post, "/session/\{wire}/moonlight/select", body={
        "scenario": session.scenario,
        "variant": session.variant,
      }),
    )
  } else {
    ignore(self.state(session))
  }
}

///|
/// The session `id`, when `token` is its own.
pub fn Sessions::find(self : Sessions, id : String, token : String) -> Session? {
  match self.map.get(id) {
    Some(session) if token != "" && session.token == token => Some(session)
    _ => None
  }
}

///|
/// Runs a command of the session's provider session. A provider that lost
/// the session (restarted, or closed it) is reconnected once: the scene
/// starts again from its scenario, and `lost` says so.
async fn[T] Sessions::run(
  self : Sessions,
  session : Session,
  command : async (String) -> T raise Failed,
) -> T raise Failed {
  command(session.wire) catch {
    Failed(code="invalid session id", ..) | Failed(code="unreachable", ..) => {
      self.connect(session)
      session.lost = "提供方重新开始了会话，场景已回到起点，之前的输入已丢失"
      command(session.wire)
    }
    e => raise e
  }
}

///|
/// The session's SceneState: its identity, generation, revision and frame,
/// the point to resynchronize from. Answers `lost` once, after a reconnection.
pub async fn Sessions::state(
  self : Sessions,
  session : Session,
) -> Json raise Failed {
  let state = self.run(session, wire => {
    self.provider.call(Get, "/session/\{wire}/moonlight/state")
  })
  if state is Object(s) {
    if s.get("scenario") is Some(String(scenario)) {
      session.scenario = scenario
    }
    if s.get("variant") is Some(variant) {
      session.variant = variant
    }
  }
  let lost = session.lost
  session.lost = ""
  { "id": session.id, "state": state, "lost": lost }
}

///|
/// The scenarios and variants the provider shows.
pub async fn Sessions::scenarios(
  self : Sessions,
  session : Session,
) -> Json raise Failed {
  self.run(session, wire => {
    self.provider.call(Get, "/session/\{wire}/moonlight/scenarios")
  })
}

///|
/// Every control, in one consistent observation.
pub async fn Sessions::inspect(
  self : Sessions,
  session : Session,
) -> Json raise Failed {
  self.run(session, wire => {
    self.provider.call(Get, "/session/\{wire}/moonlight/inspect")
  })
}

///|
/// Selects a scenario in a variant, resets it, or reloads it from current
/// code: `verb` is `select`, `reset` or `reload`. Select and reset start
/// the scenario again; reload keeps what was typed.
pub async fn Sessions::scene(
  self : Sessions,
  session : Session,
  verb : String,
  body : Json,
) -> Json raise Failed {
  guard verb is ("select" | "reset" | "reload") else {
    raise Failed(code="unknown command", reason="", message=verb)
  }
  let state = self.run(session, wire => {
    if verb == "select" {
      self.provider.call(Post, "/session/\{wire}/moonlight/select", body~)
    } else {
      self.provider.call(Post, "/session/\{wire}/moonlight/\{verb}", body={})
    }
  })
  if verb == "select" && body is Object(b) {
    if b.get("scenario") is Some(String(scenario)) {
      session.scenario = scenario
    }
    if b.get("variant") is Some(variant) {
      session.variant = variant
    }
  }
  state
}

///|
/// The frame the session shows now and the SceneState it is of. The state
/// is read before and after the screenshot; a frame that arrived between
/// them is taken again, so the pair is always consistent.
pub async fn Sessions::frame(
  self : Sessions,
  session : Session,
) -> (Bytes, Json) raise Failed {
  for _ in 0..<5 {
    let (before, shot, after) = self.run(session, wire => {
      let before = self.provider.call(Get, "/session/\{wire}/moonlight/state")
      let shot = self.provider.call(Get, "/session/\{wire}/screenshot")
      let after = self.provider.call(Get, "/session/\{wire}/moonlight/state")
      (before, shot, after)
    })
    guard shot is String(data) else { break }
    if frame_of(before) == frame_of(after) {
      let png = @base64.decode(data) catch {
        _ => raise Failed(code="unknown error", reason="", message="not base64")
      }
      return (png, after)
    }
  }
  raise Failed(
    code="unknown error",
    reason="",
    message="frames kept arriving: no consistent frame",
  )
}

///|
fn frame_of(state : Json) -> Json? {
  match state {
    Object(s) => s.get("frame")
    _ => None
  }
}

///|
/// Clicks, types into or clears one control, named by its semantic ID, or
/// the control at a point of the scene for a tap: `{"kind": "click" |
/// "type" | "clear", "semanticId": …, "text": …}` or `{"kind": "click",
/// "x": …, "y": …}`. Answers the profile's ActionRecord of it, also kept
/// for the recording: the stable action, and the outcome observed between
/// the inspections before and after.
pub async fn Sessions::act(
  self : Sessions,
  session : Session,
  request : Json,
) -> Json raise Failed {
  guard request is Object(r) &&
    r.get("kind") is Some(String("click" | "type" | "clear" as kind)) else {
    raise Failed(code="invalid argument", reason="", message="no action kind")
  }
  let before = self.inspect(session)
  let control = target(before, r)
  guard control.get("element") is Some(String(element)) &&
    control.get("semanticId") is Some(String(semantic)) else {
    raise Failed(
      code="no such element",
      reason="missing-target",
      message="no control there",
    )
  }
  let text = match r.get("text") {
    Some(String(text)) => text
    _ => ""
  }
  ignore(
    self.run(session, wire => {
      let path = "/session/\{wire}/element/\{element}"
      match kind {
        "click" => self.provider.call(Post, path + "/click", body={})
        "clear" => self.provider.call(Post, path + "/clear", body={})
        _ => self.provider.call(Post, path + "/value", body={ "text": text })
      }
    }),
  )
  let after = self.inspect(session)
  let record = record(kind, semantic, text, control, before, after)
  session.actions.push(record)
  record
}

///|
/// The control an action names: by semantic ID, which must name one
/// control, or the topmost control whose frame holds the point.
fn target(
  inspection : Json,
  request : Map[String, Json],
) -> Map[String, Json] raise Failed {
  let controls = match inspection {
    Object(i) if i.get("controls") is Some(Array(cs)) =>
      cs.filter_map(c => if c is Object(o) { Some(o) } else { None })
    _ => []
  }
  match (request.get("semanticId"), request.get("x"), request.get("y")) {
    (Some(String(id)), _, _) =>
      match
        controls.filter(c => c.get("semanticId") == Some(Json::string(id))) {
        [one] => one
        [] =>
          raise Failed(
            code="no such element",
            reason="missing-target",
            message="no control carries \{id}",
          )
        _ =>
          raise Failed(
            code="invalid selector",
            reason="ambiguous-target",
            message="several controls carry \{id}",
          )
      }
    (_, Some(Number(x, ..)), Some(Number(y, ..))) => {
      let hits = controls.filter(c => {
        guard c.get("rect") is Some(Object(r)) &&
          r.get("x") is Some(Number(rx, ..)) &&
          r.get("y") is Some(Number(ry, ..)) &&
          r.get("width") is Some(Number(w, ..)) &&
          r.get("height") is Some(Number(h, ..)) else {
          return false
        }
        x >= rx && x < rx + w && y >= ry && y < ry + h
      })
      match hits.last() {
        Some(hit) => hit
        None =>
          raise Failed(
            code="no such element",
            reason="missing-target",
            message="no control at that point",
          )
      }
    }
    _ =>
      raise Failed(
        code="invalid argument",
        reason="",
        message="name a semanticId or a point",
      )
  }
}

///|
/// The profile's ActionRecord of one action: the text of a secure control
/// is never kept, and the outcome names each control whose value or traits
/// changed, and the one focused after.
fn record(
  kind : String,
  semantic : String,
  text : String,
  control : Map[String, Json],
  before : Json,
  after : Json,
) -> Json {
  let secure = match control.get("traits") {
    Some(Array(traits)) => traits.contains(Json::string("secure"))
    _ => false
  }
  let observed = (inspection : Json) => {
    let seen : Map[String, String] = Map([])
    if inspection is Object(i) && i.get("controls") is Some(Array(cs)) {
      for c in cs {
        if c is Object(o) && o.get("semanticId") is Some(String(id)) {
          let traits = match o.get("traits") {
            Some(Array(ts)) =>
              ts
              .filter(t => t != Json::string("focused"))
              .map(t => t.stringify())
            _ => []
          }
          let value = o.get("value").map(v => v.stringify()).unwrap_or("")
          let key = seen.get(id).unwrap_or("") + value + traits.join(",") + ";"
          seen[id] = key
        }
      }
    }
    seen
  }
  let (was, now) = (observed(before), observed(after))
  // Text typed into a secure control is never shown, so the control
  // itself is what an input into it changed.
  let changed = now
    .keys()
    .filter(id => {
      was.get(id) != now.get(id) ||
      (id == semantic && kind is ("type" | "clear"))
    })
    .collect()
  changed.sort()
  let action : Map[String, Json] = {
    "kind": Json::string(if kind == "type" { "type" } else { kind }),
    "semanticId": Json::string(semantic),
    "redacted": Json::boolean(kind == "type" && secure),
  }
  if kind == "type" && !secure {
    action["text"] = Json::string(text)
  }
  let outcome : Map[String, Json] = {
    "changed": Json::array(changed.map(Json::string)),
  }
  if after is Object(a) && a.get("controls") is Some(Array(cs)) {
    for c in cs {
      if c is Object(o) &&
        o.get("traits") is Some(Array(ts)) &&
        ts.contains(Json::string("focused")) &&
        o.get("semanticId") is Some(id) {
        outcome["focus"] = id
      }
    }
  }
  let state = match after {
    Object(a) => a.get("state").unwrap_or(Json::null())
    _ => Json::null()
  }
  {
    "state": state,
    "action": Json::object(action),
    "outcome": Json::object(outcome),
  }
}

///|
/// What the session did, for trot-cli to make a flow of: the profile's
/// ActionRecords in order, with the scenario and variant they started from.
/// Moonlight keeps no flow (ADR 0003): this lives as long as the session.
pub fn Session::recording(self : Session) -> Json {
  {
    "kind": "moonlight.recording",
    "version": 1,
    "profile": profile,
    "scenario": self.scenario,
    "variant": self.variant,
    "actions": Json::array(self.actions),
  }
}

///|
/// Ends the session and its provider session.
pub async fn Sessions::close(
  self : Sessions,
  session : Session,
) -> Unit noraise {
  self.map.remove(session.id)
  ignore(
    self.provider.call(Delete, "/session/\{session.wire}") catch {
      _ => Json::null()
    },
  )
}

///|
/// Every live session, for the owner to choose one: whose it is and what it
/// shows, never its token.
pub fn Sessions::list(self : Sessions) -> Json {
  let rows = self.map
    .values()
    .map(s => {
      let row : Json = {
        "id": s.id,
        "role": if s.role == Owner {
          "owner"
        } else {
          "agent"
        },
        "scenario": s.scenario,
        "variant": s.variant,
        "actions": s.actions.length(),
      }
      row
    })
    .collect()
  { "provider": self.provider.base, "sessions": Json::array(rows) }
}
