///|
/// A frame of a live session as it was when the owner marked it, to be kept
/// as a version when what was made on it is sent, though the app has moved on
/// or its session ended since (ADR 0018). It is no version: `service`'s `hold`
/// keeps it beside the store until it is released.
pub(all) struct Held {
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
/// The live capture made of the frame.
pub fn Held::captured(self : Held, version : Int32) -> Unit {
  self.version = version
}

///|
/// The frame as text, to keep it past this process; `of` reads it back.
pub fn Held::text(self : Held) -> String {
  let json : Json = {
    "owner": self.role is Owner,
    "app": {
      "project": self.app.project,
      "origin": self.app.origin,
      "root": self.app.root,
    },
    "png": @base64.encode(self.png),
    "state": self.state,
    "digest": self.digest,
    "screen": self.screen,
    "latest": self.latest,
    "scene": self.scene,
    "version": self.version,
  }
  json.stringify()
}

///|
/// The frame `text` keeps, none for text that is not one.
pub fn Held::of(text : String) -> Held? {
  guard @wire.parsed(text)
    is Object(
      {
        "owner": owner,
        "app": app,
        "png": String(png),
        "state": state,
        "digest": String(digest),
        "screen": String(screen),
        "latest": latest,
        "scene": scene,
        "version": Number(version, ..),
        ..
      },
    ) &&
    App::of(Some(app)) is Some(app) else {
    return None
  }
  let role : Role = if owner is True { Owner } else { Agent }
  let png = @base64.decode(png) catch { _ => return None }
  let version = version.to_int()
  Some({ role, app, png, state, digest, screen, latest, scene, version, })
}
