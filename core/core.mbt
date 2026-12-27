///|
/// The binary's name, as its messages write it.
pub let binary : String = "moonlight"

///|
/// A command, as data: what the binary parsed.
#derive(Eq, Debug)
pub(all) enum Request {
  /// `moonlight doctor`.
  Doctor
  Feedback
  /// Unanswered notes grouped by screen for the director.
  FeedbackPlan(project~ : String)
  Handle(id~ : String, response~ : String, dry_run~ : Bool)
  /// `moonlight ingest`: each shot a version of its screen in `scenario`
  /// and `variant`, empty for an offline render that names neither.
  Ingest(
    project~ : String,
    shots~ : FixedArray[String],
    dry_run~ : Bool,
    scenario~ : String,
    variant~ : String,
  )
  /// `moonlight changes [--since <cursor>]`.
  Changes(since~ : String?)
  /// `moonlight db <verb>`.
  Db(DbVerb)
  /// `moonlight annotation <id> [--png <path>] [--marked <path>]`: each
  /// path "" for none.
  Annotation(id~ : String, png~ : String, marked~ : String)
  /// `moonlight verdicts`, and `GET /verdicts`.
  Verdicts
  /// `moonlight request`: a version by its ID, else a project's flow.
  RequestReview(
    version~ : Int32?,
    project~ : String,
    flow~ : String,
    note~ : String,
  )
  /// `moonlight request --withdraw <id> --reason <why>`: an agent's request
  /// kept as superseded, with why.
  Withdraw(request~ : Int32, reason~ : String)
  /// `moonlight retire --version <id>… --reason <why>`: the subject of each
  /// version leaves its project's wall, with why, until a newer version.
  Retire(versions~ : Array[Int32], reason~ : String)
  /// `POST /review`: an edit of a review, its JSON as text.
  Review(edit~ : String)
  /// `GET /flows`: every flow of every project whose source is known.
  Flows
  /// `GET /owner`: who is enrolled, and what the browser signs to enroll.
  Owner
  /// `POST /owner`: the owner's enrollment, its JSON as text.
  Enroll(registration~ : String)
  /// `POST /verdict/propose`: the statement to sign, asked for as JSON text:
  /// one subject's, or the group's of the pending decisions a page lists.
  Propose(proposal~ : String)
  /// `POST /verdict`: a signed statement, its JSON as text: one subject's,
  /// or a group's with the statements of its members.
  Decide(verdict~ : String)
  /// `GET /pending`: the owner's decisions waiting for the passkey.
  Pending
  /// `POST /pending`: the owner's decision on one subject, its JSON as text,
  /// kept pending: never a verdict until signed.
  Pend(choice~ : String)
  /// `POST /pending/remove`: a pending decision taken out, by its ID.
  Unpend(id~ : Int32)
  /// `GET /image/<digest>`: an original PNG, verified; with `thumbnail`,
  /// `GET /thumb/<digest>`: its preview, made when missing (ADR 0011).
  Image(digest~ : String, thumbnail~ : Bool)
  /// `GET /library`: the projects, each with one cover, and the versions the
  /// studio's lists need; with `project`, every version of that project;
  /// with `version` (0 for none), every version of its project.
  Library(project~ : String, version~ : Int32)
  /// `POST /owner/nonce`: what the owner signs to sign in with `nonce`.
  SignInChallenge(nonce~ : String)
  /// `POST /owner/session`: the owner's assertion over `nonce`'s statement,
  /// its JSON as text.
  SignIn(nonce~ : String, assertion~ : String)
  /// `POST /live/<id>/capture`: a provider's frame `png` at `state`, with
  /// the `digest` it said the PNG has ("") and the session's `latest` state,
  /// each state its JSON as text.
  Capture(
    project~ : String,
    screen~ : String,
    png~ : Bytes,
    state~ : String,
    digest~ : String,
    latest~ : String,
  )
  /// `POST /live/<id>/annotate`: the notes `notes`, their JSON as text,
  /// made on the frozen frame `frame` (ADR 0009).
  Annotate(frame~ : Frozen, notes~ : String)
  /// `POST /live/<id>/context`: the selection `marks`, its JSON as text,
  /// made on the frozen frame `frame`, in the live session `session`,
  /// `{"inspection", "target", "runtime"}` as JSON text: a discussion, and
  /// the context an agent starts from (ADR 0010).
  Context(frame~ : Frozen, marks~ : String, session~ : String)
  /// `moonlight image <version> --out <file> [--box x,y,w,h]… [--point
  /// x,y]…`: each mark `x,y` or `x,y,w,h`, in the order given.
  Picture(version~ : String, out~ : String, marks~ : FixedArray[String])
  /// `moonlight discussion <id>`.
  Discussion(id~ : String)
  /// `moonlight discuss <id> <kind> <text>`: an agent's entry, each option
  /// "" when not given.
  Discuss(
    id~ : String,
    kind~ : String,
    text~ : String,
    agent~ : String,
    session~ : String,
    commit~ : String,
    after~ : String,
    proposal~ : String,
  )
  /// `moonlight forward <id> <text>`: a discussion as a feedback
  /// annotation. With a plan, print its task if it still needs a reply.
  Forward(id~ : String, text~ : String, plan~ : Bool)
}

///|
/// A frozen live frame `png` at `state`, which becomes a live capture: a
/// version of `screen` under `project`, the app the provider answered,
/// whose source is `origin` at `root` ("" for none), kept as history only
/// (ADR 0010). `version` is the live capture already made of this frame,
/// 0 for none yet: a frame is captured once.
#derive(Eq, Debug, ToJson, @json.FromJson)
pub(all) struct Frozen {
  project : String
  origin : String
  root : String
  screen : String
  png : Bytes
  state : String
  digest : String
  latest : String
  version : Int32
}

///|
/// The verbs of `moonlight db`.
#derive(Eq, Debug)
pub(all) enum DbVerb {
  /// `moonlight db export`: the whole store, as JSON.
  Export
}

///|
/// What `doctor` found, and the line that fixes it.
#derive(Eq, Debug)
pub(all) struct Finding {
  finding : String
  fix : String
}

///|
/// Why `moonlight` refused a command.
#derive(Eq, Debug)
pub(all) enum Refusal {
  /// The arguments do not parse.
  Usage
  /// The store cannot be opened, read or written.
  BadStore
  /// The store is at a version newer than this binary knows.
  StoreNewer
  /// `changes --since` names a cursor older than the changes kept.
  CursorExpired
  InvalidShot
  /// An original's file is missing, or its bytes no longer have the
  /// SHA-256 its version records.
  BadImage
  /// The store keeps its images in SQLite, as releases before 0.1.15 did.
  ImagesInStore
  /// launchd does not load the service's agent.
  ServiceNotLoaded
  /// No registered provider has the scene `link` names.
  NoScene
}

///|
/// Every refusal, in the order the manual lists them.
pub fn Refusal::all() -> Array[Refusal] {
  [
    Usage,
    BadStore,
    StoreNewer,
    CursorExpired,
    InvalidShot,
    BadImage,
    ImagesInStore,
    ServiceNotLoaded,
    NoScene,
  ]
}

///|
pub impl @help.Table for Refusal with fn code(self) {
  match self {
    InvalidShot => "invalid_shot"
    Usage => "usage"
    BadStore => "bad_store"
    StoreNewer => "store_newer"
    CursorExpired => "cursor_expired"
    BadImage => "bad_image"
    ImagesInStore => "store_has_images"
    ServiceNotLoaded => "service_not_loaded"
    NoScene => "no_scene"
  }
}

///|
pub impl @help.Table for Refusal with fn help(self) {
  match self {
    InvalidShot => "Supply distinct screen names and readable PNG images."
    Usage =>
      "The arguments do not parse: the message names what is wrong, and the command's `--help` says what it takes."
    BadStore =>
      "The store (`--db`, `MOONLIGHT_DB`) cannot be opened, read or written: the message names the file and SQLite's reason."
    StoreNewer =>
      "The store is at a version newer than this binary knows: upgrade `moonlight`; an older binary never writes it. A `moonlight serve` started before the upgrade answers each read 503 with this refusal and says it on its terminal: restart it (the service, `moonlight service --help`, restarts itself)."
    CursorExpired =>
      "`changes --since` names a cursor older than the changes the store keeps: read the store whole again, then follow on from the cursor it answers."
    BadImage =>
      "An original image beside the store is missing, or its bytes no longer have the SHA-256 its version records: it is never served or written. The message names the version and the file; restore the file, or ingest the shot again."
    ImagesInStore =>
      "The store keeps its images in SQLite, as releases before 0.1.15 did, and they are not converted: empty its images and versions, or point `--db` at a new store."
    ServiceNotLoaded =>
      "launchd did not load the service's agent (`service install`): the message gives its reason."
    NoScene =>
      "`link` names an app, a target, a scenario or a variant that no registered provider has, or leaves out one of several: the message lists those there are. Or the app's provider opened no session to list its scenes, and the message says why."
  }
}

///|
/// One reason a command was refused: its code, what happened, its fix.
#derive(Eq, Debug)
pub(all) struct Fault {
  code : Refusal
  message : String
  fix : String
}

///|
/// What a command answers: the one JSON object it prints. Its lists are
/// `FixedArray`s: `moon prove` 0.1.20261126 cannot read an `Array` in an
/// enum's payload.
#derive(Eq, Debug)
pub(all) enum Answer {
  /// `doctor`'s answer: each finding with its fix.
  Doctor(findings~ : FixedArray[Finding])
  /// `changes`' answer: each change after `--since`, and the store's cursor
  /// to follow on from. Each change is its JSON as text: `moon prove`
  /// cannot read a `Json`.
  Changes(changes~ : FixedArray[String], cursor~ : String)
  /// `db export`'s answer: the whole store, its JSON as text.
  Exported(store~ : String)
  Receipt(body~ : String)
  /// A Ringmaster plan, empty when there is no work.
  Plan(text~ : String)
  /// `GET /image/<digest>`'s answer: the original PNG.
  Image(png~ : Bytes)
  /// A refusal, naming every fault at once.
  Refused(error~ : String, faults~ : FixedArray[Fault])
}

///|
/// An exit code: 0 for an answer, 1 to 125 for a refusal, so it never reads
/// as a signal or a shell's own code. Its one constructor checks the bound.
#derive(Eq, Debug)
pub struct ExitCode {
  code : Int32
}

///|
/// The only way to make an exit code: `moon prove` refuses one past 125.
pub fn ExitCode::new(
  code : Int32,
) -> ExitCode where {
  proof_require: 0 <= code && code <= 125,
} {
  { code, }
}

///|
/// The code, for the process to exit with.
pub fn ExitCode::get(self : ExitCode) -> Int32 {
  self.code
}

///|
/// The exit code a command refused for this reason exits with.
pub fn Refusal::exit_code(
  self : Refusal,
) -> ExitCode where {
  proof_ensure: result => 0 <= result.code && result.code <= 125,
} {
  match self {
    InvalidShot => ExitCode::new(6)
    Usage => ExitCode::new(2)
    BadStore => ExitCode::new(3)
    StoreNewer => ExitCode::new(4)
    CursorExpired => ExitCode::new(5)
    BadImage => ExitCode::new(7)
    ImagesInStore => ExitCode::new(8)
    ServiceNotLoaded => ExitCode::new(9)
    NoScene => ExitCode::new(10)
  }
}

///|
/// The answer when the arguments did not parse: `message` says why.
pub fn Answer::usage(message : String) -> Answer {
  Answer::refuse(
    Usage,
    message,
    "run `\{binary} --help`, then the command with what it takes",
  )
}

///|
/// The answer refusing for `code`: `message` says what happened, `fix` what
/// to do.
pub fn Answer::refuse(code : Refusal, message : String, fix : String) -> Answer {
  Refused(error=message, faults=[{ code, message, fix, }])
}

///|
/// The exit code: derived here, from the first fault's refusal.
pub fn Answer::exit_code(
  self : Answer,
) -> ExitCode where {
  proof_ensure: result => 0 <= result.code && result.code <= 125,
} {
  match self {
    Refused(faults~, ..) =>
      if faults.length() > 0 {
        faults[0].code.exit_code()
      } else {
        ExitCode::new(1)
      }
    _ => ExitCode::new(0)
  }
}
