///|
/// What a group statement is: `{"moonlight": "verdict-group/1", "members":
/// [hex SHA-256 of each member's statement, …]}`. One passkey assertion
/// over it, its challenge the group's SHA-256, signs each member it lists
/// (ADR 0005).
let group_kind : String = "verdict-group/1"

///|
/// The hex SHA-256 of `text`'s UTF-8: how a chain and a group name a
/// statement.
fn digest(text : String) -> String {
  hex(@crypto.sha256(@utf8.encode(text)))
}

///|
/// The members a group statement lists, each a statement's hex SHA-256, or
/// a refusal for anything else: a group of none, or naming one twice.
fn group_members(text : String) -> Array[String] raise Declined {
  guard (@json.parse(text) catch { _ => Json::null() }) is Object(o) &&
    o.get("moonlight") == Some(Json::string(group_kind)) &&
    o.get("members") is Some(Array(members)) &&
    !members.is_empty() &&
    o.length() == 2 else {
    raise Declined("认可组无效")
  }
  let hashes : Array[String] = []
  for m in members {
    guard m is String(h) &&
      h.length() == 64 &&
      h.iter().all(c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) &&
      !hashes.contains(h) else {
      raise Declined("认可组无效")
    }
    hashes.push(h)
  }
  hashes
}

///|
/// Whether the group statement `group` lists the statement `text`.
fn in_group(group : String, text : String) -> Bool {
  (group_members(group) catch { _ => return false }).contains(digest(text))
}

///|
/// One statement of a verdict, as `chosen` makes it: the decision on its
/// subject, what it covers and the statement before it on that subject.
priv struct Member {
  subject : Subject
  covers : Json
  previous : String
  text : String
}

///|
fn Member::parse(text : String) -> Member raise Declined {
  let statement = @json.parse(text) catch { _ => Json::null() }
  guard statement is Object(statement) &&
    statement.get("moonlight") == Some("verdict/1") &&
    statement.get("decision") is Some(String("approve" | "reopen")) &&
    statement.get("subject") is Some(subject) &&
    statement.get("covers") is Some(covers) &&
    statement.get("previous") is Some(String(previous)) else {
    raise Declined("认可内容无效")
  }
  { subject: Subject::parse(subject), covers, previous, text, }
}

///|
/// Why the member no longer stands for its subject, which is `now`: it
/// covers what the subject is no more, or another verdict came after the
/// one it names; "" while it stands.
fn Member::stale(
  self : Member,
  tx : @db.Tx,
  now : Result[Current, String],
) -> String raise {
  let changed = match now {
    Ok(current) => reason(tx, self.covers, current.covers)
    Err(why) => why
  }
  if changed != "" {
    changed
  } else if previous(tx, self.subject) != self.previous {
    "期间有新的认可"
  } else {
    ""
  }
}

///|
/// Keeps the member as a verdict, its `assertion` over its own statement,
/// `signed` "", or over the group statement `signed`; its subject's pending
/// decision, when it is this statement, is signed and leaves.
fn Member::record(
  self : Member,
  tx : @db.Tx,
  assertion : Assertion,
  signed : String,
) -> Unit raise {
  let key = self.subject.key()
  let id = tx.query(
    "INSERT INTO verdicts(subject,statement,credential,authenticator,client,signature,signed) VALUES(?,?,?,?,?,?,?) RETURNING id",
    [
      Text(key),
      Text(self.text),
      Text(assertion.credential),
      Blob(assertion.authenticator),
      Blob(assertion.client),
      Blob(assertion.signature),
      Text(signed),
    ],
  )[0].int(0)
  tx.execute("DELETE FROM pending WHERE subject=? AND statement=?", [
    Text(key),
    Text(self.text),
  ])
  tx.change(
    kind="verdict",
    id=id.to_string(),
    from=None,
    to=Some(@json.parse(self.text)),
  )
}

///|
/// What a subject is, in the owner's words: project, screen, scenario,
/// variant and target, or the flow and its target.
fn Subject::name(self : Subject) -> String {
  let parts = match self {
    Visual(project~, screen~, scenario~, variant~, target~) =>
      [project, screen, scenario, variant, @review.target_label(target)]
    Flow(project~, flow~, target~) =>
      [project, "流程 " + flow, @review.target_label(target)]
  }
  parts.filter(p => p != "").join(" · ")
}

///|
/// What `subject` is now, or why it can take nothing.
async fn present(
  store : @db.Store,
  subject : Subject,
) -> Result[Current, String] noraise {
  Ok(now(store, subject)) catch {
    Declined(why) => Err(why)
    _ => Err("无法读取当前内容")
  }
}

///|
/// Keeps the owner's decision on one subject pending: the statement of it
/// as it is now (`chosen`), in place of any decision pending on it. It is
/// never a verdict, and shows as waiting for the passkey.
async fn pend(store : @db.Store, db : String, json : Json) -> @core.Answer {
  let (subject, text) = chosen(store, db, json)
  writing(store, tx => {
    tx.execute("DELETE FROM pending WHERE subject=?", [Text(subject.key())])
    let id = tx.query(
      "INSERT INTO pending(subject,statement) VALUES(?,?) RETURNING id",
      [Text(subject.key()), Text(text)],
    )[0].int(0)
    tx.change(
      kind="pending",
      id=id.to_string(),
      from=None,
      to=Some(@json.parse(text)),
    )
  })
  receipt(true)
}

///|
/// Takes the pending decision `id` out: nothing is signed of it.
fn unpend(store : @db.Store, id : Int32) -> @core.Answer raise {
  writing(store, tx => {
    guard tx.query("SELECT statement FROM pending WHERE id=?", [Int(id)])
      is [row] else {
      raise Declined("没有这个待签的决定：\{id}")
    }
    tx.execute("DELETE FROM pending WHERE id=?", [Int(id)])
    tx.change(
      kind="pending",
      id=id.to_string(),
      from=Some(@json.parse(row.text(0))),
      to=None,
    )
  })
  receipt(true)
}

///|
/// Every pending decision, oldest first: `{"id", "subject", "name",
/// "decision", "covers", "sha256", "at", "stale"}`, `sha256` its
/// statement's, which a page sends back to have it signed, and `stale` why
/// it can be signed no more, or "".
async fn pending(store : @db.Store) -> Array[Json] {
  let rows = reading(store, tx => {
    tx
    .query("SELECT id,statement,at FROM pending ORDER BY id", [])
    .map(row => (row.int(0), row.text(1), row.text(2)))
  })
  let list : Array[Json] = []
  for row in rows {
    let (id, text, at) = row
    let fields = match (@json.parse(text) catch { _ => Json::null() }) {
      Object(o) => o
      _ => Map([])
    }
    let field = (key : String) => fields.get(key).unwrap_or(Json::null())
    let (name, stale) = match (Some(Member::parse(text)) catch { _ => None }) {
      Some(one) => {
        let now = present(store, one.subject)
        (one.subject.name(), reading(store, tx => one.stale(tx, now)))
      }
      None => ("", "认可内容无效")
    }
    list.push({
      "id": id,
      "subject": field("subject"),
      "name": name,
      "decision": field("decision"),
      "covers": field("covers"),
      "sha256": digest(text),
      "at": at,
      "stale": stale,
    })
  }
  list
}

///|
/// The group statement over the pending decisions a page lists, each
/// `{"id", "sha256"}` as `pending` answered it: only those, and of them only
/// those that stand as they were shown. One taken out, changed since or
/// stale is left out and named. Answers the group to sign, with `members`,
/// the statements it lists, and `stale`, each `{"id", "name", "reason"}`.
async fn propose_group(store : @db.Store, json : Json) -> @core.Answer {
  guard json is Array(items) && !items.is_empty() else {
    raise Declined("没有要签名的决定")
  }
  let shown : Array[(Int32, String)] = []
  for item in items {
    guard item is Object(o) &&
      o.get("id") is Some(Number(id, ..)) &&
      o.get("sha256") is Some(String(sha)) else {
      raise Declined("待签列表无效")
    }
    if !shown.iter().any(s => s.0 == id.to_int()) {
      shown.push((id.to_int(), sha))
    }
  }
  let members : Array[Member] = []
  let stale : Array[Json] = []
  let left = (id : Int32, name : String, reason : String) => {
    stale.push({ "id": id, "name": name, "reason": reason })
  }
  for item in shown {
    let (id, sha) = item
    let kept = reading(store, tx => {
      tx
      .query("SELECT statement FROM pending WHERE id=?", [Int(id)])
      .map(row => row.text(0))
    })
    guard kept is [text] else {
      left(id, "待签 #\{id}", "已取出")
      continue
    }
    guard (Some(Member::parse(text)) catch { _ => None }) is Some(one) else {
      left(id, "待签 #\{id}", "认可内容无效")
      continue
    }
    guard digest(text) == sha else {
      left(id, one.subject.name(), "显示后被改动，请重新查看")
      continue
    }
    let now = present(store, one.subject)
    let why = reading(store, tx => one.stale(tx, now))
    if why == "" {
      members.push(one)
    } else {
      left(id, one.subject.name(), why)
    }
  }
  guard !members.is_empty() else {
    raise Declined(
      "没有可签名的决定：" +
      stale
      .map(s => {
        guard s is Object(o) &&
          o.get("name") is Some(String(name)) &&
          o.get("reason") is Some(String(reason)) else {
          return ""
        }
        "\{name}（\{reason}）"
      })
      .join("；"),
    )
  }
  let group : Json = {
    "moonlight": group_kind,
    "members": members.map(m => Json::string(digest(m.text))),
  }
  reading(store, tx => {
    to_sign(tx, group.stringify(), {
      "members": members.map(m => Json::string(m.text)),
      "stale": Json::array(stale),
    })
  })
}

///|
/// Records each member of the group statement `group`, signed by the
/// enrolled owner's `assertion`: `members` are their statements, each
/// listed in the group, about subjects of their own. A member stale by now
/// is left out and named; the rest are recorded. Answers `{"changed",
/// "signed", "stale"}`, `stale` each `{"name", "reason"}`.
async fn decide_group(
  store : @db.Store,
  group : String,
  assertion : Assertion,
  members : Json?,
) -> @core.Answer {
  let listed = group_members(group)
  guard members is Some(Array(texts)) && !texts.is_empty() else {
    raise Declined("认可组无效")
  }
  let members : Array[Member] = []
  for text in texts {
    guard text is String(text) else { raise Declined("认可组无效") }
    let one = Member::parse(text)
    guard listed.contains(digest(text)) else {
      raise Declined("不在所签的认可组里：\{one.subject.name()}")
    }
    guard !members.iter().any(m => m.subject.key() == one.subject.key()) else {
      raise Declined("认可组无效：同一对象出现两次")
    }
    members.push(one)
  }
  assertion.check(owner_key(store, assertion), group)
  let nows = []
  for one in members {
    nows.push(present(store, one.subject))
  }
  let stale : Array[Json] = writing(store, tx => {
    let stale : Array[Json] = []
    for i, one in members {
      let why = one.stale(tx, nows[i])
      if why == "" {
        one.record(tx, assertion, group)
      } else {
        stale.push({ "name": one.subject.name(), "reason": why })
      }
    }
    stale
  })
  let signed = members.length() - stale.length()
  let answer : Json = {
    "changed": signed > 0,
    "signed": signed,
    "stale": Json::array(stale),
  }
  Receipt(body=answer.stringify())
}
