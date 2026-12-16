///|
/// A frame of a live session as it was when the owner marked it, to be kept
/// as a version when what was made on it is sent, though the app has moved on
/// or its session ended since (ADR 0017). It lives in this process alone.
pub struct Held {
  /// Whose session it is of: the owner's also needs the owner's browser.
  role : Role
  app : App
  png : Bytes
  state : Json
  digest : String
  /// The title of the scene it shows, the screen it is filed as.
  screen : String
  /// The latest SceneState seen of the session before it.
  latest : Json
  /// Its `{"inspection", "target", "runtime"}`, which a context names.
  scene : Json
  /// The live capture made of it, 0 before one: it is captured once.
  mut version : Int32
}

///|
/// How many frames are held at most: past it the oldest goes, left by a
/// browser that was closed on its notes.
let holding : Int32 = 64

///|
/// The frame the owner marked, `frame`, as the session shows it. Refused for
/// a provider that names no app, and when the app has moved on to another
/// frame since, as the marks would then be on pixels nobody saw.
pub async fn Sessions::freeze(
  self : Sessions,
  session : Session,
  frame : Int32,
) -> Held raise Failed {
  let app = session.shown_app()
  let latest = session.latest
  // Before the capture: a frame that is still `frame` after it is the one
  // inspected.
  let inspection = self.inspect(session)
  let (png, state, digest) = self.capture(session)
  let shown = @wire.state_of(state)
  guard shown.frame == frame else {
    raise Failed(
      code="unknown error",
      reason="frame-changed",
      message="标注之后画面变了（第 \{frame} 帧 → 第 \{shown.frame} 帧），请在新画面上重新标注",
    )
  }
  let screen = match
    @wire.variants_of(self.scenarios(session))
    .iter()
    .find_first(v => v.scenario == shown.scenario && v.title != "") {
    Some(v) => v.title
    None => shown.scenario
  }
  let scene : Json = {
    "inspection": inspection,
    "target": session.target,
    "runtime": session.runtime,
  }
  {
    role: session.role,
    app,
    png,
    state,
    digest,
    screen,
    latest,
    scene,
    version: 0,
  }
}

///|
/// Holds the frame `frame` of the session (`freeze`), and answers the id
/// that names it, as hard to guess as a session's token.
pub async fn Sessions::hold(
  self : Sessions,
  session : Session,
  frame : Int32,
) -> String raise Failed {
  let held = self.freeze(session, frame)
  let id = token()
  self.held[id] = held
  if self.held.length() > holding && self.held.keys().next() is Some(oldest) {
    self.held.remove(oldest)
  }
  id
}

///|
/// The frame held as `id`.
pub fn Sessions::held(self : Sessions, id : String) -> Held? {
  self.held.get(id)
}

///|
/// Lets the frame held as `id` go.
pub fn Sessions::release(self : Sessions, id : String) -> Unit {
  self.held.remove(id)
}

///|
/// The live capture made of the frame.
pub fn Held::captured(self : Held, version : Int32) -> Unit {
  self.version = version
}
