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
/// The string field `key` of a request, or an error naming it.
fn text(
  object : Map[String, Json],
  key : String,
  path : @json.JsonPath,
) -> String raise @json.JsonDecodeError {
  match object.get(key) {
    Some(String(value)) => value
    _ => raise path.error("a request's `\{key}` is a string")
  }
}

///|
pub impl @json.FromJson for Request with fn from_json(json, path) {
  guard json is Object(object) && object.get("command") is Some(String(command)) else {
    raise path.error("a request is an object naming its `command`")
  }
  match command {
    "feedback" => Feedback
    "handle" if object.get("id") is Some(String(id)) &&
      object.get("response") is Some(String(response)) &&
      object.get("dry_run") is Some(True | False) =>
      Handle(id~, response~, dry_run=object.get("dry_run") == Some(true))
    "ingest" if object.get("project") is Some(String(project)) &&
      object.get("shots") is Some(shots) &&
      object.get("dry_run") is Some(True | False) =>
      Ingest(
        project~,
        shots=@json.from_json(shots, path~),
        dry_run=object.get("dry_run") == Some(true),
        scenario=match object.get("scenario") {
          Some(String(scenario)) => scenario
          _ => ""
        },
        variant=match object.get("variant") {
          Some(String(variant)) => variant
          _ => ""
        },
      )
    "doctor" => Doctor
    "changes" => Changes(since=optional_from(object.get("since"), path))
    "db" if object.get("verb") is Some(String("export")) => Db(Export)
    "bind" =>
      Bind(
        project=text(object, "project", path),
        checkout=optional_from(object.get("checkout"), path),
      )
    "annotation" =>
      Annotation(
        id=text(object, "id", path),
        png=text(object, "png", path),
        marked=text(object, "marked", path),
      )
    "verdicts" => Verdicts
    "request_review" =>
      RequestReview(
        version=optional_from(object.get("version"), path),
        project=text(object, "project", path),
        flow=text(object, "flow", path),
        note=text(object, "note", path),
      )
    "withdraw" if object.get("request") is Some(Number(request, ..)) =>
      Withdraw(request=request.to_int(), reason=text(object, "reason", path))
    "retire" if object.get("versions") is Some(versions) =>
      Retire(
        versions=@json.from_json(versions, path~),
        reason=text(object, "reason", path),
      )
    "review" => Review(edit=text(object, "edit", path))
    "flows" => Flows
    "owner" => Owner
    "enroll" => Enroll(registration=text(object, "registration", path))
    "propose" => Propose(proposal=text(object, "proposal", path))
    "decide" => Decide(verdict=text(object, "verdict", path))
    "pending" => Pending
    "pend" => Pend(choice=text(object, "choice", path))
    "unpend" if object.get("id") is Some(Number(id, ..)) =>
      Unpend(id=id.to_int())
    "image" =>
      Image(
        digest=text(object, "digest", path),
        thumbnail=object.get("thumbnail") == Some(true),
      )
    "library" =>
      Library(
        project=text(object, "project", path),
        version=match object.get("version") {
          Some(Number(n, ..)) => n.to_int()
          _ => 0
        },
      )
    "sign_in_challenge" => SignInChallenge(nonce=text(object, "nonce", path))
    "sign_in" =>
      SignIn(
        nonce=text(object, "nonce", path),
        assertion=text(object, "assertion", path),
      )
    "capture" if object.get("png") is Some(png) =>
      Capture(
        project=text(object, "project", path),
        screen=text(object, "screen", path),
        png=@json.from_json(png, path~),
        state=text(object, "state", path),
        digest=text(object, "digest", path),
        latest=text(object, "latest", path),
      )
    "annotate" if object.get("frame") is Some(frame) =>
      Annotate(
        frame=@json.from_json(frame, path~),
        notes=text(object, "notes", path),
      )
    "context" if object.get("frame") is Some(frame) =>
      Context(
        frame=@json.from_json(frame, path~),
        marks=text(object, "marks", path),
        session=text(object, "session", path),
      )
    "picture" if object.get("marks") is Some(marks) =>
      Picture(
        version=text(object, "version", path),
        out=text(object, "out", path),
        marks=@json.from_json(marks, path~),
      )
    "discussion" => Discussion(id=text(object, "id", path))
    "discuss" =>
      Discuss(
        id=text(object, "id", path),
        kind=text(object, "kind", path),
        text=text(object, "text", path),
        agent=text(object, "agent", path),
        session=text(object, "session", path),
        commit=text(object, "commit", path),
        after=text(object, "after", path),
        proposal=text(object, "proposal", path),
      )
    "forward" =>
      Forward(id=text(object, "id", path), text=text(object, "text", path))
    _ => raise path.error("no command `\{command}`")
  }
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
