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
/// The statement of the owner's decision on a subject as it is now:
/// `{"decision": "approve" | "reopen", "version": id}` or with `project` and
/// `flow`, as the browser asks it; with the subject it is about.
async fn chosen(
  store : @db.Store,
  db : String,
  json : Json,
) -> (Subject, String) {
  guard json is Object(o) &&
    o.get("decision") is Some(String("approve" | "reopen" as decision)) else {
    raise Declined("认可决定无效")
  }
  let text = (key : String) => {
    match o.get(key) {
      Some(String(value)) => value
      _ => ""
    }
  }
  let version = match o.get("version") {
    Some(Number(n, ..)) => Some(n.to_int())
    _ => None
  }
  let (subject, current) = named(store, version, text("project"), text("flow"))
  // The statement signs the picture's digest: its file is checked first
  // (ADR 0011).
  if current.covers is Object(covers) &&
    covers.get("digest") is Some(String(_)) &&
    covers.get("version") is Some(Number(id, ..)) {
    version_original(store, db, id.to_int()) |> ignore
  }
  reading(store, tx => {
    let statement : Json = {
      "moonlight": "verdict/1",
      "decision": decision,
      "subject": ToJson::to_json(subject),
      "covers": current.covers,
      "source": current.source,
      "previous": previous(tx, subject),
    }
    (subject, statement.stringify())
  })
}

///|
/// What the owner signs: one subject's statement (`chosen`), or with
/// `members` the group of the pending decisions the page lists
/// (`propose_group`). Answers it with its WebAuthn challenge and the owner's
/// credential.
async fn propose(store : @db.Store, db : String, json : Json) -> @core.Answer {
  if json is Object(o) && o.get("members") is Some(members) {
    return propose_group(store, members)
  }
  let (_, statement) = chosen(store, db, json)
  reading(store, tx => to_sign(tx, statement, {}))
}

///|
/// Records an owner's verdict: a statement `propose` answered, signed by
/// the enrolled owner's passkey; for a group, each member, but one that is
/// stale (`decide_group`). A statement about a subject that changed since,
/// or after another verdict on it, is refused as stale.
async fn decide(store : @db.Store, json : Json) -> @core.Answer {
  guard json is Object(o) && o.get("statement") is Some(String(text)) else {
    raise Declined("invalid verdict")
  }
  let assertion = Assertion::from_json(json)
  if (@json.parse(text) catch { _ => Json::null() }) is Object(statement) &&
    statement.get("moonlight") == Some(Json::string(group_kind)) {
    return decide_group(store, text, assertion, o.get("members"))
  }
  let one = Member::parse(text)
  assertion.check(owner_key(store, assertion), text)
  let current = now(store, one.subject)
  writing(store, tx => {
    let stale = one.stale(tx, Ok(current))
    guard stale == "" else { raise Declined("已过时：\{stale}") }
    one.record(tx, assertion, "")
  })
  receipt(true)
}

///|
/// Keeps an agent's proposal or call for review as a request: never a verdict.
async fn request_review(
  store : @db.Store,
  version : Int32?,
  project : String,
  flow : String,
  note : String,
) -> @core.Answer {
  let (subject, _) = named(store, version, project, flow)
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
}

///|
/// Withdraws an agent's request, with why: it is kept, answered superseded,
/// and asks the owner nothing more. A verdict is never touched.
fn withdraw(
  store : @db.Store,
  request : Int32,
  reason : String,
) -> @core.Answer raise {
  guard reason.trim() != "" else {
    raise Declined("请用 --reason 说明为何撤回")
  }
  writing(store, tx => {
    guard tx.query(
        "SELECT coalesce(w.reason,'') FROM requests r LEFT JOIN withdrawals w ON w.request=r.id WHERE r.id=?",
        [Int(request)],
      )
      is [row] else {
      raise Declined("没有这个请求：\{request}")
    }
    guard row.text(0) == "" else {
      raise Declined("请求 \{request} 已撤回：\{row.text(0)}")
    }
    tx.execute("INSERT INTO withdrawals(request,reason) VALUES(?,?)", [
      Int(request),
      Text(reason),
    ])
    tx.change(
      kind="withdrawal",
      id=request.to_string(),
      from=None,
      to=Some({ "reason": reason }),
    )
  })
  receipt(true)
}

///|
/// Retires the subject of each of `versions`, with why: the app no longer
/// draws it. Its versions so far leave the wall and stay as history, and
/// what was asked of it stands superseded; a newer version brings it back.
/// A verdict is never touched.
fn retire(
  store : @db.Store,
  versions : Array[Int32],
  reason : String,
) -> @core.Answer raise {
  guard reason.trim() != "" else {
    raise Declined("请用 --reason 说明为何退役")
  }
  guard !versions.is_empty() else {
    raise Declined("请用 --version 指明版本")
  }
  writing(store, tx => {
    for version in versions {
      guard version_subject(tx, version) is Some((subject, _)) else {
        raise Declined("没有这个版本：\{version}")
      }
      // It holds until a version made after it, of any subject.
      let id = tx.query(
        "INSERT INTO retirements(subject,through,reason) SELECT ?,max(id),? FROM versions RETURNING id",
        [Text(subject.key()), Text(reason)],
      )[0].int(0)
      tx.change(
        kind="retirement",
        id=id.to_string(),
        from=None,
        to=Some({ "subject": ToJson::to_json(subject), "reason": reason }),
      )
    }
  })
  receipt(true)
}

///|
/// Every verdict with whether its signature, its owner and its chain verify,
/// and whether it still covers its subject, with the reason when not; every
/// request, with why it stands no more, or ""; every pending decision, never
/// a verdict; and the owner, whose key's fingerprint a consumer pins.
async fn verdicts(store : @db.Store) -> @core.Answer {
  let record = record(store)
  // What each subject is now, or why it can take nothing, read once.
  let currents : Map[String, Result[Current, String]] = Map([])
  async fn judged(subject : Subject) -> Result[Current, String] {
    match currents.get(subject.key()) {
      Some(current) => current
      None => {
        let current = present(store, subject)
        currents[subject.key()] = current
        current
      }
    }
  }
  let requests : Array[Json] = []
  for r in record.requests {
    // A visual request needs only its target; a flow stands only as its
    // ledger and replay hold it now.
    let superseded = match
      (Some(Subject::parse(r.subject)) catch { _ => None }) {
      Some(subject) =>
        match (Ok(subject.targeted()) catch { Declined(why) => Err(why) }) {
          Err(why) => why
          Ok(_) if subject is Flow(..) =>
            match judged(subject) {
              Err(why) => why
              Ok(_) => ""
            }
          Ok(_) => ""
        }
      None => ""
    }
    requests.push({
      "id": r.id,
      "subject": r.subject,
      "note": r.note,
      "at": r.at,
      "superseded": match record.ended(r) {
        "" => superseded
        ended => ended
      },
    })
  }
  let list = []
  for v in record.verdicts {
    let subject = Some(
      Subject::parse(v.fields.get("subject").unwrap_or(Json::null())),
    ) catch {
      _ => None
    }
    let stale = match subject {
      Some(subject) if subject.key() == v.key => {
        let now = judged(subject)
        reading(store, tx => v.stale(tx, now))
      }
      _ => "认可对象无效"
    }
    let field = (key : String) => v.fields.get(key).unwrap_or(Json::null())
    list.push(
      (
        {
          "id": v.id,
          "subject": field("subject"),
          "decision": field("decision"),
          "covers": field("covers"),
          "source": field("source"),
          "at": v.at,
          "verified": v.verified,
          "current": stale == "",
          "reason": stale,
          "evidence": {
            "statement": v.text,
            "group": v.signed,
            "credential": v.assertion.credential,
            "authenticator": @base64.encode(v.assertion.authenticator),
            "client": @base64.encode(v.assertion.client),
            "signature": @base64.encode(v.assertion.signature),
          },
        } : Json),
    )
  }
  let owner = reading(store, tx => owner(tx))
  let answer : Json = {
    "owner": owner,
    "verdicts": list,
    "requests": requests,
    "pending": Json::array(pending(store)),
  }
  Receipt(body=answer.stringify())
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
