///|
/// `{"command": "doctor"}`: the command's name in snake case under
/// `command`, its fields beside it.
pub impl ToJson for Request with fn to_json(self) {
  match self {
    Feedback => { "command": "feedback" }
    Handle(id~, response~, dry_run~) =>
      {
        "command": "handle",
        "id": id,
        "response": response,
        "dry_run": dry_run,
      }
    Ingest(project~, shots~, dry_run~, scenario~, variant~) =>
      {
        "command": "ingest",
        "project": project,
        "shots": shots,
        "dry_run": dry_run,
        "scenario": scenario,
        "variant": variant,
      }
    Doctor => { "command": "doctor" }
    Changes(since~) => { "command": "changes", "since": optional_json(since) }
    Db(Export) => { "command": "db", "verb": "export" }
    Bind(project~, checkout~) =>
      {
        "command": "bind",
        "project": project,
        "checkout": optional_json(checkout),
      }
    Annotation(id~, png~, marked~) =>
      { "command": "annotation", "id": id, "png": png, "marked": marked }
    Verdicts => { "command": "verdicts" }
    RequestReview(version~, project~, flow~, note~) =>
      {
        "command": "request_review",
        "version": optional_json(version),
        "project": project,
        "flow": flow,
        "note": note,
      }
    Withdraw(request~, reason~) =>
      { "command": "withdraw", "request": request, "reason": reason }
    Retire(versions~, reason~) =>
      { "command": "retire", "versions": versions, "reason": reason }
    Review(edit~) => { "command": "review", "edit": edit }
    Flows => { "command": "flows" }
    Owner => { "command": "owner" }
    Enroll(registration~) =>
      { "command": "enroll", "registration": registration }
    Propose(proposal~) => { "command": "propose", "proposal": proposal }
    Decide(verdict~) => { "command": "decide", "verdict": verdict }
    Pending => { "command": "pending" }
    Pend(choice~) => { "command": "pend", "choice": choice }
    Unpend(id~) => { "command": "unpend", "id": id }
    Image(digest~, thumbnail~) =>
      { "command": "image", "digest": digest, "thumbnail": thumbnail }
    Library(project~, version~) =>
      { "command": "library", "project": project, "version": version }
    SignInChallenge(nonce~) =>
      { "command": "sign_in_challenge", "nonce": nonce }
    SignIn(nonce~, assertion~) =>
      { "command": "sign_in", "nonce": nonce, "assertion": assertion }
    Capture(project~, screen~, png~, state~, digest~, latest~) =>
      {
        "command": "capture",
        "project": project,
        "screen": screen,
        "png": ToJson::to_json(png),
        "state": state,
        "digest": digest,
        "latest": latest,
      }
    Annotate(frame~, notes~) =>
      { "command": "annotate", "frame": ToJson::to_json(frame), "notes": notes }
    Context(frame~, marks~, session~) =>
      {
        "command": "context",
        "frame": ToJson::to_json(frame),
        "marks": marks,
        "session": session,
      }
    Picture(version~, out~, marks~) =>
      {
        "command": "picture",
        "version": version,
        "out": out,
        "marks": ToJson::to_json(marks),
      }
    Discussion(id~) => { "command": "discussion", "id": id }
    Discuss(id~, kind~, text~, agent~, session~, commit~, after~, proposal~) =>
      {
        "command": "discuss",
        "id": id,
        "kind": kind,
        "text": text,
        "agent": agent,
        "session": session,
        "commit": commit,
        "after": after,
        "proposal": proposal,
      }
    Forward(id~, text~) => { "command": "forward", "id": id, "text": text }
  }
}

///|
/// The request `json` holds, each key it names known: what `ToJson` writes,
/// `scenario`, `variant`, `thumbnail`, `version` of a library and an
/// optional field also left out.
pub impl @json.FromJson for Request with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  let request = match (fields.command(), fields.verb()) {
    ("feedback", None) => Feedback
    ("handle", None) =>
      Handle(
        id=fields.need("id"),
        response=fields.need("response"),
        dry_run=fields.need("dry_run"),
      )
    ("ingest", None) =>
      Ingest(
        project=fields.need("project"),
        shots=fields.need("shots"),
        dry_run=fields.need("dry_run"),
        scenario=fields.or("scenario", ""),
        variant=fields.or("variant", ""),
      )
    ("doctor", None) => Doctor
    ("changes", None) => Changes(since=fields.optional("since"))
    ("db", Some("export")) => Db(Export)
    ("bind", None) =>
      Bind(project=fields.need("project"), checkout=fields.optional("checkout"))
    ("annotation", None) =>
      Annotation(
        id=fields.need("id"),
        png=fields.need("png"),
        marked=fields.need("marked"),
      )
    ("verdicts", None) => Verdicts
    ("request_review", None) =>
      RequestReview(
        version=fields.optional("version"),
        project=fields.need("project"),
        flow=fields.need("flow"),
        note=fields.need("note"),
      )
    ("withdraw", None) =>
      Withdraw(request=fields.need("request"), reason=fields.need("reason"))
    ("retire", None) =>
      Retire(versions=fields.need("versions"), reason=fields.need("reason"))
    ("review", None) => Review(edit=fields.need("edit"))
    ("flows", None) => Flows
    ("owner", None) => Owner
    ("enroll", None) => Enroll(registration=fields.need("registration"))
    ("propose", None) => Propose(proposal=fields.need("proposal"))
    ("decide", None) => Decide(verdict=fields.need("verdict"))
    ("pending", None) => Pending
    ("pend", None) => Pend(choice=fields.need("choice"))
    ("unpend", None) => Unpend(id=fields.need("id"))
    ("image", None) =>
      Image(
        digest=fields.need("digest"),
        thumbnail=fields.or("thumbnail", false),
      )
    ("library", None) =>
      Library(project=fields.need("project"), version=fields.or("version", 0))
    ("sign_in_challenge", None) => SignInChallenge(nonce=fields.need("nonce"))
    ("sign_in", None) =>
      SignIn(nonce=fields.need("nonce"), assertion=fields.need("assertion"))
    ("capture", None) =>
      Capture(
        project=fields.need("project"),
        screen=fields.need("screen"),
        png=fields.need("png"),
        state=fields.need("state"),
        digest=fields.need("digest"),
        latest=fields.need("latest"),
      )
    ("annotate", None) =>
      Annotate(frame=fields.need("frame"), notes=fields.need("notes"))
    ("context", None) =>
      Context(
        frame=fields.need("frame"),
        marks=fields.need("marks"),
        session=fields.need("session"),
      )
    ("picture", None) =>
      Picture(
        version=fields.need("version"),
        out=fields.need("out"),
        marks=fields.need("marks"),
      )
    ("discussion", None) => Discussion(id=fields.need("id"))
    ("discuss", None) =>
      Discuss(
        id=fields.need("id"),
        kind=fields.need("kind"),
        text=fields.need("text"),
        agent=fields.need("agent"),
        session=fields.need("session"),
        commit=fields.need("commit"),
        after=fields.need("after"),
        proposal=fields.need("proposal"),
      )
    ("forward", None) => Forward(id=fields.need("id"), text=fields.need("text"))
    (command, verb) => raise fields.unknown(command, verb)
  }
  fields.end()
  request
}

///|
pub impl ToJson for Finding with fn to_json(self) {
  { "finding": ToJson::to_json(self.finding), "fix": ToJson::to_json(self.fix) }
}

///|
pub impl @json.FromJson for Finding with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("finding") is Some(String(finding)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a finding is `{\"finding\", \"fix\"}`")
  }
  { finding, fix, }
}

///|
pub impl ToJson for Refusal with fn to_json(self) {
  Json::string(@help.Table::code(self))
}

///|
pub impl @json.FromJson for Refusal with fn from_json(json, path) {
  guard json is String(code) else { raise path.error("a code is a string") }
  match
    Refusal::all().search_by(refusal => @help.Table::code(refusal) == code) {
    Some(i) => Refusal::all()[i]
    None => raise path.error("no refusal `\{code}`")
  }
}

///|
pub impl ToJson for Fault with fn to_json(self) {
  {
    "code": ToJson::to_json(self.code),
    "message": ToJson::to_json(self.message),
    "fix": ToJson::to_json(self.fix),
  }
}

///|
pub impl @json.FromJson for Fault with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("code") is Some(code) &&
    object.get("message") is Some(String(message)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a fault is `{\"code\", \"message\", \"fix\"}`")
  }
  { code: @json.from_json(code, path~), message, fix, }
}

///|
/// An answer prints its fields alone, with no tag naming it.
pub impl ToJson for Answer with fn to_json(self) {
  match self {
    Doctor(findings~) => { "findings": ToJson::to_json(findings) }
    Changes(changes~, cursor~) =>
      {
        "changes": ToJson::to_json(changes.map(parsed)),
        "cursor": ToJson::to_json(cursor),
      }
    Receipt(body~) => parsed(body)
    Image(png~) => { "png": ToJson::to_json(png) }
    Exported(store~) => parsed(store)
    Refused(error~, faults~) =>
      { "error": ToJson::to_json(error), "faults": ToJson::to_json(faults) }
  }
}

///|
/// Reads the first variant whose fields fit.
pub impl @json.FromJson for Answer with fn from_json(json, path) {
  guard json is Object(object) else {
    raise path.error("an answer is an object")
  }
  if object.get("findings") is Some(findings) {
    Doctor(findings=@json.from_json(findings, path~))
  } else if object.get("png") is Some(png) && object.length() == 1 {
    Image(png=@json.from_json(png, path~))
  } else if object.get("changes") is Some(Array(changes)) &&
    object.get("cursor") is Some(String(cursor)) {
    Changes(
      changes=FixedArray::from_array(changes.map(change => change.stringify())),
      cursor~,
    )
  } else if object.get("version") is Some(_) && object.get("tables") is Some(_) {
    Exported(store=json.stringify())
  } else if object.get("error") is Some(String(error)) &&
    object.get("faults") is Some(faults) {
    Refused(error~, faults=@json.from_json(faults, path~))
  } else {
    if object.contains("changed") ||
      (object.contains("versions") && object.contains("cursor")) {
      return Receipt(body=json.stringify())
    }
    raise path.error("no answer has these fields")
  }
}

///|
/// An optional field, as JSON: its value, or `null`. `ToJson::to_json` on
/// the option itself writes MoonBit's own form, an array: `[4]`, `[]`.
pub fn[T : ToJson] optional_json(value : T?) -> Json {
  match value {
    Some(value) => ToJson::to_json(value)
    None => Json::null()
  }
}

///|
/// An optional field read back from `optional_json`: its value, or `None`
/// for `null` or no field at all. `json` is the object's field, as `get`
/// answers it.
pub fn[T : @json.FromJson] optional_from(
  json : Json?,
  path : @json.JsonPath,
) -> T? raise @json.JsonDecodeError {
  match json {
    None | Some(Null) => None
    Some(json) => Some(@json.from_json(json, path~))
  }
}

///|
/// A JSON text the store answered, as JSON again; a text that is not JSON
/// stays a string.
fn parsed(text : String) -> Json {
  @json.parse(text) catch {
    _ => Json::string(text)
  }
}
