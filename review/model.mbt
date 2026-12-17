///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Version {
  id : Int32
  project : String
  checkout : String
  reason : String
  screen : String
  digest : String
  revision : Int32
  submission : Int32
  submitted : String
  favourite : Bool
  /// The approve toggle of earlier releases, kept as history: no owner gave
  /// it, so it is never a verdict (ADR 0004).
  approved : Bool
  scenario : String
  variant : String
  /// The commit the screen was rendered from, or "" when unknown.
  source : String
  /// The target its observation names, `ios/iphone`, or "" for none: part
  /// of its subject (ADR 0007).
  target : String
  /// Why it cannot stand for its target, the profile's Reason, or "" when
  /// it can: fixed when it was kept, as a version never changes.
  eligibility : String
  /// The provider's observation of its frame, or `null` when unknown.
  observation : Json
  /// It stands for its subject now, the one its project's wall shows: its
  /// subject's latest eligible version, else, where none is, its latest,
  /// as history (ADR 0007).
  current : Bool
  /// Where its subject stands with its owner, seen from this version: an
  /// approval of another version leaves it open or requested.
  standing : Standing
  annotations : Array[Annotation]
  /// The discussions pinned to selections on it, each with its entries in
  /// the order written (ADR 0010).
  discussions : Array[Discussion]
}

///|
/// The eligibility of a live capture: a frame kept for feedback or for a
/// copied context is history, never current, never approved, and reopens
/// no approval (ADR 0010).
pub let live_capture : String = "live-capture"

///|
/// One mark of a selection: a point, or a box from it when `width` and
/// `height` are not 0, in fractions from the top left, with the owner's
/// words on it, "" for none.
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Mark {
  x : Double
  y : Double
  width : Double
  height : Double
  text : String
}

///|
/// A discussion: what an agent and the owner said about a selection on a
/// live capture, as the agent recorded it. It is never delivered.
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Discussion {
  id : Int32
  version : Int32
  marks : Array[Mark]
  at : String
  entries : Array[Entry]
}

///|
/// One entry of a discussion, as an agent wrote it: `kind` is `summary`,
/// `proposal`, `decision` (the agent's report of the owner's choice, never
/// a verdict), `change` (with its `commit`, and the version captured after
/// it, `after`, or 0), or `feedback`, the discussion forwarded as
/// `annotation`, whose delivery is `checkout` and `issue`. `session` is the
/// agent's session reference, "" for none; `proposal` the proposal a
/// decision chose, or 0.
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Entry {
  id : Int32
  kind : String
  text : String
  agent : String
  session : String
  proposal : Int32
  commit : String
  after : Int32
  annotation : Int32
  checkout : String
  issue : Int32
  at : String
}

///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Annotation {
  id : Int32
  /// Where it is on its version, in fractions from the top left: a point,
  /// or a box from that point when `width` and `height` are not 0.
  x : Double
  y : Double
  width : Double
  height : Double
  text : String
  response : String
  saved : String
  status : String
  checkout : String
  attempt : Int32
  issue : Int32
  action : String
  failure : String
  progress : String
  events : Array[Event]
}

///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Event {
  state : String
  detail : String
  at : String
}

///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) enum Edit {
  Send(Int32, Int32)
  Favourite(Int32, Bool)
  Pin(Int32, Double, Double, String, String)
}

///|
pub let review_title : String = "处理画面反馈"

///|
pub let review_description : String = "查看每条标注所在版本的原图和位置，对照当前画面核实问题。按需调整并验证，逐条回复处理结果。"

///|
/// A flow of a project's trot-cli ledger, read where it lives: its steps are
/// the route and each state on it.
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Flow {
  project : String
  flow : String
  title : String
  /// The target the ledger binds it to, `ios/iphone`, or "" for none.
  target : String
  /// Where it stands with its owner: superseded, with what to do, while it
  /// can take no verdict.
  standing : Standing
  steps : Array[Step]
}

///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Step {
  name : String
  description : String
  screen : String
  state : String
}

///|
/// Where a subject stands with its owner, as the service answers it.
#derive(Eq, Debug)
pub(all) enum Standing {
  /// Neither decided nor asked about.
  Open
  /// An agent asked the owner to review it, saying this.
  Requested(String)
  /// The owner approved what it shows, then.
  Approved(String)
  /// The owner approved it before it changed: why, and since when.
  Reopened(String)
  /// The owner decided it, `approve` or `reopen`, and the decision waits
  /// for the passkey: not a verdict until signed (ADR 0005).
  Pending(String)
  /// No verdict can be given about it, and requests about it are kept as
  /// history: why, and what to do (`evidence_required`).
  Superseded(String)
}

///|
/// A standing as answers carry it: `{"state": "open" | "requested" |
/// "approved" | "reopened" | "pending" | "superseded"}`, with the request's
/// `note`, the approval's `at`, the pending `decision`, or why it was
/// reopened or superseded, `reason`.
pub impl ToJson for Standing with fn to_json(self) {
  match self {
    Open => { "state": "open" }
    Requested(note) => { "state": "requested", "note": note }
    Approved(at) => { "state": "approved", "at": at }
    Reopened(reason) => { "state": "reopened", "reason": reason }
    Pending(decision) => { "state": "pending", "decision": decision }
    Superseded(reason) => { "state": "superseded", "reason": reason }
  }
}

///|
pub impl @json.FromJson for Standing with fn from_json(json, path) {
  let text = (o : Map[String, Json], key : String) => {
    match o.get(key) {
      Some(String(s)) => s
      _ => raise @json.JsonDecodeError((path, "missing \{key}"))
    }
  }
  guard json is Object(o) && o.get("state") is Some(String(state)) else {
    raise @json.JsonDecodeError((path, "not a standing"))
  }
  match state {
    "open" => Open
    "requested" => Requested(text(o, "note"))
    "approved" => Approved(text(o, "at"))
    "reopened" => Reopened(text(o, "reason"))
    "pending" => Pending(text(o, "decision"))
    "superseded" => Superseded(text(o, "reason"))
    _ => raise @json.JsonDecodeError((path, "unknown standing \{state}"))
  }
}

///|
/// The subject a version's visual verdict is about, as the server signs it.
pub fn Version::subject(self : Version) -> Json {
  visual_subject(
    project=self.project,
    screen=self.screen,
    scenario=self.scenario,
    variant=self.variant,
    target=self.target,
  )
}

///|
/// The subject a flow's verdict is about, as the server signs it.
pub fn Flow::subject(self : Flow) -> Json {
  flow_subject(project=self.project, flow=self.flow, target=self.target)
}

///|
/// A visual subject as a statement signs it and the store keeps it: its
/// fields in this order, which the signature covers. `target` is a target's
/// key, left out when "", so a subject kept before targets keeps its key.
pub fn visual_subject(
  project~ : String,
  screen~ : String,
  scenario~ : String,
  variant~ : String,
  target~ : String = "",
) -> Json {
  let subject : Map[String, Json] = {
    "kind": "visual",
    "project": project,
    "screen": screen,
    "scenario": scenario,
    "variant": variant,
  }
  if target != "" {
    subject["target"] = Json::string(target)
  }
  Json::object(subject)
}

///|
/// A flow subject as a statement signs it and the store keeps it: `target`
/// is the key of the target its ledger binds it to, left out when "", so a
/// subject kept before flows had targets keeps its key.
pub fn flow_subject(
  project~ : String,
  flow~ : String,
  target~ : String = "",
) -> Json {
  let subject : Map[String, Json] = {
    "kind": "flow",
    "project": project,
    "flow": flow,
  }
  if target != "" {
    subject["target"] = Json::string(target)
  }
  Json::object(subject)
}

///|
/// The enrolled owner as `verdicts` answers it: the public key a consumer
/// pins, base64 DER SubjectPublicKeyInfo, and its SHA-256 fingerprint.
#derive(Eq)
pub(all) struct Owner {
  key : String
  public_key : String
}

///|
/// The owner in a `verdicts` answer, or `None` before one is enrolled.
pub fn owner_of(json : Json) -> Owner? {
  guard json is Object(o) &&
    o.get("owner") is Some(Object(owner)) &&
    owner.get("key") is Some(String(key)) &&
    owner.get("public_key") is Some(String(public_key)) else {
    return None
  }
  Some({ key, public_key, })
}

///|
/// A profile Variant as a version's variant: its locale, appearance and
/// size, the words the browser shows, then its `textCategory` and its `id`
/// where it has them, so two text sizes or two ids never share a label
/// (ADR 0015, 0012).
pub fn variant_label(variant : Json) -> String {
  match variant {
    String(text) => text
    Object(v) => {
      let field = (key : String) => {
        match v.get(key) {
          Some(String(s)) => s
          Some(Number(n, ..)) => n.to_int().to_string()
          _ => ""
        }
      }
      let shown = [
          field("locale"),
          field("appearance"),
          field("width") + "×" + field("height"),
          field("textCategory"),
        ]
        .filter(p => p != "" && p != "×")
        .join(" ")
      [shown, field("id")].filter(p => p != "").join(" · ")
    }
    _ => ""
  }
}

///|
/// The name a link gives the provider's `variant` among its scenario's: its
/// `id`, or its label where it has none (ADR 0012, 0019).
pub fn variant_key(variant : Json) -> String {
  match variant {
    Object({ "id": String(id), .. }) if id != "" => id
    _ => variant_label(variant)
  }
}

///|
/// Whether a mark lies on its version: a point, `width` and `height` both
/// 0, or a box of both, with every edge inside, in fractions from the top
/// left (ADR 0009).
pub fn valid_mark(
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) -> Bool {
  x >= 0 &&
  y >= 0 &&
  width >= 0 &&
  height >= 0 &&
  (width == 0) == (height == 0) &&
  x + width <= 1 &&
  y + height <= 1
}

///|
/// Whether a note's text can be kept: some words, at most 500 characters.
pub fn valid_note(text : String) -> Bool {
  text.trim() != "" && text.length() <= 500
}

///|
/// Where a note is on its version, in words, for whoever acts on it: a
/// point, or a box from that point, in percent from the top left.
pub fn place(x : Double, y : Double, width : Double, height : Double) -> String {
  let pc = (f : Double) => (f * 100.0).round().to_int().to_string() + "%"
  if width == 0.0 && height == 0.0 {
    return "the point \{pc(x)} across and \{pc(y)} down the image"
  }
  "the box from \{pc(x)} across and \{pc(y)} down the image, \{pc(width)} of its width wide and \{pc(height)} of its height high"
}

///|
/// A project as the studio's overview lists it: its cover, the first
/// version of its latest submission, which it was and when, how many
/// versions the project has and how many that submission made. The studio
/// reads a project's versions only when it is opened (ADR 0011).
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Listing {
  project : String
  checkout : String
  reason : String
  cover : Int32
  submission : Int32
  submitted : String
  mut versions : Int32
  mut batch : Int32
}
