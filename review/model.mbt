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
  annotations : Array[Annotation]
}

///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Annotation {
  id : Int32
  x : Double
  y : Double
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
/// An owner's verdict as `verdicts` answers it, its evidence left to the
/// server: the browser shows only those that verify.
#derive(Eq)
pub(all) struct Verdict {
  subject : Json
  decision : String
  covers : Json
  at : String
  verified : Bool
  current : Bool
  reason : String
}

///|
/// An agent's request for review: never a verdict.
#derive(Eq)
pub(all) struct Request {
  subject : Json
  note : String
  at : String
}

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
  /// Why it can take no verdict now, and what to do, or "" when it can.
  superseded : String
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
/// Where a subject stands with its owner.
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
  /// No verdict can be given about it, and requests about it are kept as
  /// history: why, and what to do (`evidence_required`).
  Superseded(String)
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
/// Where `subject` stands: its latest verified verdict decides, and an
/// approval of an earlier version or flow is reopened, with its reason. `id`
/// is the version shown, for a visual subject, else 0.
pub fn standing(
  subject : Json,
  id : Int32,
  verdicts : Array[Verdict],
  requests : Array[Request],
) -> Standing {
  let missing = evidence_required(subject)
  if missing != "" {
    return Superseded(missing)
  }
  let latest = verdicts
    .iter()
    .filter(v => v.verified && v.subject == subject)
    .last()
  match latest {
    Some(v) if v.decision == "approve" =>
      // A flow's verdict names no version; a version's names the one it saw.
      match v.covers {
        Object(o) if o.get("version") is Some(Number(n, ..)) =>
          if n.to_int() == id {
            return Approved(v.at)
          } else if !v.current {
            return Reopened(v.reason)
          }
        _ => return if v.current { Approved(v.at) } else { Reopened(v.reason) }
      }
    _ => ()
  }
  let since = latest.map(v => v.at).unwrap_or("")
  match
    requests.iter().filter(r => r.subject == subject && r.at > since).last() {
    Some(r) => Requested(r.note)
    None => Open
  }
}

///|
/// Reads `verdicts`' answer: its verdicts and requests.
pub fn verdicts_of(json : Json) -> (Array[Verdict], Array[Request]) raise {
  guard json is Object(o) &&
    o.get("verdicts") is Some(Array(rows)) &&
    o.get("requests") is Some(Array(asked)) else {
    fail("no verdicts")
  }
  let text = (o : Map[String, Json], key : String) => {
    match o.get(key) {
      Some(String(s)) => s
      _ => ""
    }
  }
  let verdicts = rows.filter_map(row => {
    guard row is Object(r) else { return None }
    Some({
      subject: r.get("subject").unwrap_or(Json::null()),
      decision: text(r, "decision"),
      covers: r.get("covers").unwrap_or(Json::null()),
      at: text(r, "at"),
      verified: r.get("verified") is Some(True),
      current: r.get("current") is Some(True),
      reason: text(r, "reason"),
    })
  })
  let requests = asked.filter_map(row => {
    guard row is Object(r) else { return None }
    Some({
      subject: r.get("subject").unwrap_or(Json::null()),
      note: text(r, "note"),
      at: text(r, "at"),
    })
  })
  (verdicts, requests)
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
/// size, the words the browser shows.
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
      [
        field("locale"),
        field("appearance"),
        field("width") + "×" + field("height"),
      ]
      .filter(p => p != "" && p != "×")
      .join(" ")
    }
    _ => ""
  }
}
