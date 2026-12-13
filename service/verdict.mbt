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
/// request, with why it stands no more, or ""; and the owner, whose key's
/// fingerprint a consumer pins.
pub async fn verdicts(db : String) -> @core.Answer {
  deciding(db, store => {
    let record = record(store)
    // What each subject is now, or why it can take nothing, read once.
    let currents : Map[String, Result[Current, String]] = Map([])
    async fn judged(subject : Subject) -> Result[Current, String] {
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
        "superseded": superseded,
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
