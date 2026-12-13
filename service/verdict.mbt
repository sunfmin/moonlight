///|
/// What a verdict or a request is about. A visual subject is a screen in one
/// scenario and variant on one target, `ios/iphone`, or "" for none, which
/// no verdict covers (ADR 0007); a flow subject is a flow of the project's trot-cli
/// ledger, which Moonlight reads and never copies (ADR 0003), on the target
/// the ledger binds it to, or "" for none, which no verdict covers either.
priv enum Subject {
  Visual(
    project~ : String,
    screen~ : String,
    scenario~ : String,
    variant~ : String,
    target~ : String,
  )
  Flow(project~ : String, flow~ : String, target~ : String)
}

///|
/// The subject as the store keeps and a statement signs it.
impl ToJson for Subject with fn to_json(self) {
  match self {
    Visual(project~, screen~, scenario~, variant~, target~) =>
      @review.visual_subject(project~, screen~, scenario~, variant~, target~)
    Flow(project~, flow~, target~) =>
      @review.flow_subject(project~, flow~, target~)
  }
}

///|
fn Subject::parse(json : Json) -> Subject raise Declined {
  guard json is Object(o) && o.get("project") is Some(String(project)) else {
    raise Declined("认可对象无效")
  }
  let text = (key : String) => {
    match o.get(key) {
      Some(String(value)) => value
      _ => raise Declined("认可对象无效")
    }
  }
  let target = match o.get("target") {
    None => ""
    Some(String(key)) if key != "" => key
    _ => raise Declined("认可对象无效")
  }
  match o.get("kind") {
    Some(String("visual")) =>
      Visual(
        project~,
        screen=text("screen"),
        scenario=text("scenario"),
        variant=text("variant"),
        target~,
      )
    Some(String("flow")) => Flow(project~, flow=text("flow"), target~)
    _ => raise Declined("认可对象无效")
  }
}

///|
fn Subject::key(self : Subject) -> String {
  ToJson::to_json(self).stringify()
}

///|
/// What a subject is now: what a verdict covers, compared field by field,
/// and the source revision it came from, kept as evidence only.
priv struct Current {
  covers : Json
  source : String
}

///|
/// The subject of a version: its screen, scenario, variant and target. A
/// version that cannot stand for its target, or names none, is history only:
/// nothing is asked or decided by it (ADR 0007).
fn of_version(tx : @db.Tx, version : Int32) -> Subject raise {
  guard tx.query(
      "SELECT project,screen,scenario,variant,target,eligibility FROM history WHERE id=?",
      [Int(version)],
    )
    is [row] else {
    raise Declined("没有这个版本")
  }
  let subject = Visual(
    project=row.text(0),
    screen=row.text(1),
    scenario=row.text(2),
    variant=row.text(3),
    target=row.text(4),
  )
  let missing = @review.evidence_required(ToJson::to_json(subject))
  guard missing == "" else { raise Declined(missing) }
  guard row.text(5) == "" else {
    raise Declined(
      "这张图不能用于认可：\{@review.eligibility_label(row.text(5))}。只作历史；请在\{@review.target_label(row.text(4))}的真机宿主上重新截取",
    )
  }
  subject
}

///|
/// The current version of a visual subject, the latest that stands for its
/// target: a verdict covers it by its ID, with the runtime that rendered
/// it. A version of another host, of unknown provenance or mislabeled never
/// becomes current, whatever its pixels (ADR 0007).
fn latest(tx : @db.Tx, subject : Subject) -> Current raise {
  guard subject is Visual(project~, screen~, scenario~, variant~, target~) else {
    raise Declined("认可对象无效")
  }
  let missing = @review.evidence_required(ToJson::to_json(subject))
  guard missing == "" else { raise Declined(missing) }
  guard tx.query(
      "SELECT id,digest,source,provenance FROM history WHERE project=? AND screen=? AND scenario=? AND variant=? AND target=? AND eligibility='' ORDER BY id DESC LIMIT 1",
      [Text(project), Text(screen), Text(scenario), Text(variant), Text(target)],
    )
    is [row] else {
    raise Declined(
      "没有在\{@review.target_label(target)}真机宿主上截取的版本，不能认可",
    )
  }
  {
    covers: {
      "version": row.int(0),
      "digest": row.text(1),
      "runtime": runtime_of(row.text(3)),
    },
    source: row.text(2),
  }
}

///|
/// What `subject` is now, read from the store or the ledger. A flow stands
/// only on the target the ledger binds it to now, replayed on that target's
/// device (`replayed`); else it is refused with what to do (ADR 0007).
async fn now(store : @db.Store, subject : Subject) -> Current {
  match subject {
    Visual(..) => reading(store, tx => latest(tx, subject))
    Flow(project~, flow~, target~) => {
      let (current, bound, missing) = flow_now(
        reading(store, tx => root_of(tx, project)),
        flow,
      )
      guard bound != "" else { raise Declined(missing) }
      let legacy = @review.evidence_required(ToJson::to_json(subject))
      guard legacy == "" else { raise Declined(legacy) }
      guard bound == target else {
        raise Declined(
          "流程的目标平台从\{@review.target_label(target)}变为\{@review.target_label(bound)}：请在新目标的宿主上重放后再认可",
        )
      }
      guard missing == "" else { raise Declined(missing) }
      current
    }
  }
}

///|
/// What `subject` is now, or why it can take no verdict, read once per
/// listing: `currents` keeps each subject's answer by its key.
async fn cached(
  store : @db.Store,
  currents : Map[String, Result[Current, String]],
  subject : Subject,
) -> Result[Current, String] {
  match currents.get(subject.key()) {
    Some(current) => current
    None => {
      let current : Result[Current, String] = Ok(now(store, subject)) catch {
        Declined(why) => Err(why)
        _ => Err("无法读取当前内容")
      }
      currents[subject.key()] = current
      current
    }
  }
}

///|
/// Why a verdict no longer covers its subject, or "" while it does.
fn reason(tx : @db.Tx, covered : Json, current : Json) -> String raise {
  if covered == current {
    return ""
  }
  guard covered is Object(was) && current is Object(now) else {
    return "认可内容无效"
  }
  if now.get("version") is Some(Number(_) as latest) {
    let revision = (version : Json?) => {
      let id : Int32 = match version {
        Some(Number(n, ..)) => n.to_int()
        _ => 0
      }
      match tx.query("SELECT revision FROM versions WHERE id=?", [Int(id)]) {
        [row] => "r\{row.int(0)}"
        _ => "?"
      }
    }
    return "新版本 \{revision(Some(latest))} 取代了认可的 \{revision(was.get("version"))}"
  }
  let parts = []
  if was.get("steps") != now.get("steps") {
    parts.push("路线或中间状态变了")
  }
  if was.get("script") != now.get("script") {
    parts.push("动作或预期结果变了")
  }
  parts.join("，")
}

///|
/// The latest statement signed about a subject, by its SHA-256: the next
/// verdict names it, so an old signature cannot be replayed over a new one.
fn previous(tx : @db.Tx, subject : Subject) -> String raise {
  match
    tx.query(
      "SELECT statement FROM verdicts WHERE subject=? ORDER BY id DESC LIMIT 1",
      [Text(subject.key())],
    ) {
    [row] => hex(@crypto.sha256(@utf8.encode(row.text(0))))
    _ => ""
  }
}

///|
/// The subject a browser or agent names: `{"version": id}` or
/// `{"project": …, "flow": …}`, the flow on the target its ledger binds it
/// to, with what it is now. One that can take no verdict now is refused,
/// with what to do.
async fn named(store : @db.Store, json : Json) -> (Subject, Current) {
  let subject = match json {
    Object(o) if o.get("version") is Some(Number(n, ..)) =>
      reading(store, tx => of_version(tx, n.to_int()))
    Object(o) if o.get("project") is Some(String(project)) &&
      o.get("flow") is Some(String(flow)) => {
      let (_, target, _) = flow_now(
        reading(store, tx => root_of(tx, project)),
        flow,
      )
      Flow(project~, flow~, target~)
    }
    _ => raise Declined("认可对象无效")
  }
  (subject, now(store, subject))
}

///|
/// The statement the owner signs to approve or reopen a subject as it is now:
/// `{"decision": "approve" | "reopen", "version": id}` or with `project` and
/// `flow`. Answers it with its WebAuthn challenge and the owner's credential.
pub async fn propose(db : String, json : Json) -> @core.Answer {
  deciding(db, store => {
    guard json is Object(o) &&
      o.get("decision") is Some(String("approve" | "reopen" as decision)) else {
      raise Declined("认可决定无效")
    }
    let (subject, current) = named(store, json)
    reading(store, tx => {
      guard owner(tx) is Object(who) &&
        who.get("credential") is Some(credential) else {
        raise Declined("请先登记主人")
      }
      let statement : Json = {
        "moonlight": "verdict/1",
        "decision": decision,
        "subject": ToJson::to_json(subject),
        "covers": current.covers,
        "source": current.source,
        "previous": previous(tx, subject),
      }
      let text = statement.stringify()
      let answer : Json = {
        "statement": text,
        "challenge": challenge(text),
        "credential": credential,
      }
      Receipt(body=answer.stringify())
    })
  })
}

///|
/// Records an owner's verdict: the statement `propose` answered, signed by
/// the enrolled owner's passkey. A statement about a subject that changed
/// since, or after another verdict on it, is refused as stale.
pub async fn decide(db : String, json : Json) -> @core.Answer {
  guard json is Object(o) && o.get("statement") is Some(String(text)) else {
    return @core.Answer::usage("invalid verdict")
  }
  deciding(db, store => {
    let assertion = Assertion::from_json(json)
    let statement = @json.parse(text) catch { _ => Json::null() }
    guard statement is Object(statement) &&
      statement.get("moonlight") == Some("verdict/1") &&
      statement.get("decision") is Some(String("approve" | "reopen")) &&
      statement.get("subject") is Some(subject) &&
      statement.get("covers") is Some(covers) &&
      statement.get("previous") is Some(String(signed_previous)) else {
      raise Declined("认可内容无效")
    }
    let subject = Subject::parse(subject)
    let key = reading(store, tx => {
      match
        tx.query("SELECT key FROM owners WHERE credential=?", [
          Text(assertion.credential),
        ]) {
        [row] => row.blob(0)
        _ => raise Declined("不是主人的通行密钥")
      }
    })
    assertion.check(key, text)
    let current = now(store, subject)
    writing(store, tx => {
      let stale = reason(tx, covers, current.covers)
      guard stale == "" else { raise Declined("已过时：\{stale}") }
      guard previous(tx, subject) == signed_previous else {
        raise Declined("已过时：期间有新的认可")
      }
      let id = tx.query(
        "INSERT INTO verdicts(subject,statement,credential,authenticator,client,signature) VALUES(?,?,?,?,?,?) RETURNING id",
        [
          Text(subject.key()),
          Text(text),
          Text(assertion.credential),
          Blob(assertion.authenticator),
          Blob(assertion.client),
          Blob(assertion.signature),
        ],
      )[0].int(0)
      tx.change(
        kind="verdict",
        id=id.to_string(),
        from=None,
        to=Some(@json.parse(text)),
      )
    })
    |> ignore
    receipt(true)
  })
}

///|
/// Keeps an agent's proposal or call for review as a request: never a verdict.
pub async fn request(db : String, json : Json) -> @core.Answer {
  deciding(db, store => {
    let note = match json {
      Object(o) if o.get("note") is Some(String(note)) => note
      _ => ""
    }
    let (subject, _) = named(store, json)
    writing(store, tx => {
      let id = tx.query(
        "INSERT INTO requests(subject,note) VALUES(?,?) RETURNING id",
        [Text(subject.key()), Text(note)],
      )[0].int(0)
      tx.change(
        kind="request",
        id=id.to_string(),
        from=None,
        to=Some({ "subject": ToJson::to_json(subject), "note": note }),
      )
    })
    |> ignore
    receipt(true)
  })
}

///|
/// Every verdict with whether its signature, its owner and its chain verify,
/// and whether it still covers its subject, with the reason when not; every
/// request; and the owner, whose key's fingerprint a consumer pins.
pub async fn verdicts(db : String) -> @core.Answer {
  deciding(db, store => {
    let (rows, keys, asked) = reading(store, tx => {
      let keys : Map[String, Bytes] = Map([])
      for row in tx.query("SELECT credential,key FROM owners", []) {
        keys[row.text(0)] = row.blob(1)
      }
      let rows = tx.query(
        "SELECT id,subject,statement,credential,authenticator,client,signature,at FROM verdicts ORDER BY id",
        [],
      )
      let asked = tx.query(
        "SELECT id,subject,note,at FROM requests ORDER BY id",
        [],
      )
      (rows, keys, asked)
    })
    let currents : Map[String, Result[Current, String]] = Map([])
    let requests : Array[Json] = []
    for r in asked {
      let subject = @json.parse(r.text(1)) catch { _ => Json::null() }
      // A flow stands only as its ledger and replay hold it now.
      let superseded = match @review.evidence_required(subject) {
        "" =>
          match (Some(Subject::parse(subject)) catch { _ => None }) {
            Some(Flow(..) as flow) =>
              match cached(store, currents, flow) {
                Err(why) => why
                Ok(_) => ""
              }
            _ => ""
          }
        missing => missing
      }
      requests.push({
        "id": r.int(0),
        "subject": subject,
        "note": r.text(2),
        "at": r.text(3),
        "superseded": superseded,
      })
    }
    let chain : Map[String, String] = Map([])
    let list = []
    for row in rows {
      let text = row.text(2)
      let statement = @json.parse(text) catch { _ => Json::null() }
      let fields = match statement {
        Object(o) => o
        _ => Map([])
      }
      let subject_key = row.text(1)
      let kept : Assertion = {
        credential: row.text(3),
        authenticator: row.blob(4),
        client: row.blob(5),
        signature: row.blob(6),
      }
      let signed_ok = match keys.get(kept.credential) {
        Some(key) => kept.verifies(key, text)
        None => false
      }
      let chained = fields.get("previous") ==
        Some(Json::string(chain.get(subject_key).unwrap_or("")))
      chain[subject_key] = hex(@crypto.sha256(@utf8.encode(text)))
      let subject = Some(
        Subject::parse(fields.get("subject").unwrap_or(Json::null())),
      ) catch {
        _ => None
      }
      let stale = match subject {
        Some(subject) if subject.key() == subject_key =>
          match cached(store, currents, subject) {
            Ok(current) =>
              reading(store, tx => {
                reason(
                  tx,
                  fields.get("covers").unwrap_or(Json::null()),
                  current.covers,
                )
              })
            Err(why) => why
          }
        _ => "认可对象无效"
      }
      let json : Json = {
        "id": row.int(0),
        "subject": fields.get("subject").unwrap_or(Json::null()),
        "decision": fields.get("decision").unwrap_or(Json::null()),
        "covers": fields.get("covers").unwrap_or(Json::null()),
        "source": fields.get("source").unwrap_or(Json::null()),
        "at": row.text(7),
        "verified": signed_ok && chained,
        "current": stale == "",
        "reason": stale,
        "evidence": {
          "statement": text,
          "credential": row.text(3),
          "authenticator": @base64.encode(row.blob(4)),
          "client": @base64.encode(row.blob(5)),
          "signature": @base64.encode(row.blob(6)),
        },
      }
      list.push(json)
    }
    let owner = reading(store, tx => owner(tx))
    let answer : Json = {
      "owner": owner,
      "verdicts": list,
      "requests": requests,
    }
    Receipt(body=answer.stringify())
  })
}

///|
/// A read whose refusal reaches the caller as itself: the store reports
/// any other error raised inside a transaction as its own failure.
fn[T] reading(store : @db.Store, body : (@db.Tx) -> T raise) -> T raise {
  match store.read(tx => kept(() => body(tx))) {
    Ok(value) => value
    Err(why) => raise Declined(why)
  }
}

///|
/// A write, as `reading` is a read.
fn[T] writing(store : @db.Store, body : (@db.Tx) -> T raise) -> T raise {
  match store.write(dry_run=false, tx => kept(() => body(tx))).0 {
    Ok(value) => value
    Err(why) => raise Declined(why)
  }
}

///|
fn[T] kept(body : () -> T raise) -> Result[T, String] raise {
  Ok(body()) catch {
    Declined(why) => Err(why)
    e => raise e
  }
}

///|
/// Opens the store for `body`; a refusal answers as a usage refusal, its
/// reason for the owner, anything else as the store's failure.
async fn deciding(
  db : String,
  body : async (@db.Store) -> @core.Answer,
) -> @core.Answer {
  with_store(db, store => {
    body(store) catch {
      Declined(why) => @core.Answer::usage(why)
      @db.Failed(why) => raise @db.Failed(why)
      e => raise @db.Failed(e.to_string())
    }
  })
}
