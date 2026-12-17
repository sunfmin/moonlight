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
/// Refuses a subject that names no target, with what to do: only a version
/// observed, or a flow replayed, on its target's own host stands for it
/// (ADR 0007).
fn Subject::targeted(self : Subject) -> Unit raise Declined {
  let missing = @review.evidence_required(ToJson::to_json(self))
  guard missing == "" else { raise Declined(missing) }
}

///|
/// What a subject is now: what a verdict covers, compared field by field,
/// and the source revision it came from, kept as evidence only.
priv struct Current {
  covers : Json
  source : String
}

///|
/// The order that makes a visual subject's current version first: its
/// latest eligible one, else its latest, which is history only (ADR 0007),
/// a live capture last, as it is never current (ADR 0010). `latest` and
/// the library both rank by it.
let ranking : String = "eligibility='\{@review.live_capture}',eligibility<>'',id DESC"

///|
/// What a visual subject on `target` is now, from the first of its
/// versions by `ranking`, whose row begins `id,digest,source,provenance,
/// eligibility`. A verdict covers the version by its ID, with the runtime
/// that rendered it. A version of another host, of unknown provenance or
/// mislabeled never becomes current, whatever its pixels (ADR 0007).
fn Current::ranked(row : @moondb.Row, target~ : String) -> Current raise {
  guard row.text(4) == "" else { raise uncaptured(target) }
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
/// Why a visual subject on `target` can take nothing: no version of it was
/// captured on that target's own host.
fn uncaptured(target : String) -> Declined {
  Declined(
    "没有在\{@review.target_label(target)}真机宿主上截取的版本，不能认可",
  )
}

///|
/// The subject of a version: its screen, scenario, variant and target. A
/// version that cannot stand for its target, or names none, is history only:
/// nothing is asked or decided by it (ADR 0007).
fn of_version(tx : @db.Tx, version : Int32) -> Subject raise {
  guard version_subject(tx, version)
    is Some((Visual(target~, ..) as subject, eligibility)) else {
    raise Declined("没有这个版本")
  }
  subject.targeted()
  guard eligibility == "" else {
    raise Declined(
      "这张图不能用于认可：\{@review.eligibility_label(eligibility)}。只作历史；请在\{@review.target_label(target)}的真机宿主上重新截取",
    )
  }
  subject
}

///|
/// The subject of version `version`, whatever it can stand for, with its
/// eligibility; none for a version the store does not keep.
fn version_subject(tx : @db.Tx, version : Int32) -> (Subject, String)? raise {
  guard tx.query(
      "SELECT project,screen,scenario,variant,target,eligibility FROM history WHERE id=?",
      [Int(version)],
    )
    is [row] else {
    return None
  }
  Some(
    (
      Visual(
        project=row.text(0),
        screen=row.text(1),
        scenario=row.text(2),
        variant=row.text(3),
        target=row.text(4),
      ),
      row.text(5),
    ),
  )
}

///|
/// The latest retirement of each subject, `subject` alone when not "": its
/// subject's key, reason, time, and whether it holds, as no version of the
/// subject but a live capture came after it.
fn retirements(
  tx : @db.Tx,
  subject~ : String = "",
) -> Map[String, Retirement] raise {
  let kept : Map[String, Retirement] = Map([])
  for
    r in tx.query(
      (
        #|SELECT subject,reason,at,NOT EXISTS(SELECT 1 FROM history h WHERE h.id>r.through
        #|  AND h.project=r.subject->>'project' AND h.screen=r.subject->>'screen'
        #|  AND h.scenario=r.subject->>'scenario' AND h.variant=r.subject->>'variant'
        #|  AND h.target=coalesce(r.subject->>'target','') AND h.eligibility<>?)
        #|FROM retirements r WHERE ? IN ('',subject) ORDER BY id
      ),
      [Text(@review.live_capture), Text(subject)],
    ) {
    kept[r.text(0)] = {
      why: "已退役：\{r.text(1)}",
      at: r.text(2),
      holds: r.int(3) == 1,
    }
  }
  kept
}

///|
/// Why `subject` is retired now, or "" while it is not.
fn retirement(tx : @db.Tx, subject : Subject) -> String raise {
  gone(retirements(tx, subject=subject.key()), subject.key())
}

///|
/// Why the subject `key` is retired now, among `retirements`, or "".
fn gone(retirements : Map[String, Retirement], key : String) -> String {
  match retirements.get(key) {
    Some({ holds: true, why, .. }) => why
    _ => ""
  }
}

///|
/// What a visual subject is now: its current version (`Current::ranked`).
fn latest(tx : @db.Tx, subject : Subject) -> Current raise {
  guard subject is Visual(project~, screen~, scenario~, variant~, target~) else {
    raise Declined("认可对象无效")
  }
  match
    tx.query(
      "SELECT id,digest,source,provenance,eligibility FROM history WHERE project=? AND screen=? AND scenario=? AND variant=? AND target=? ORDER BY \{ranking} LIMIT 1",
      [Text(project), Text(screen), Text(scenario), Text(variant), Text(target)],
    ) {
    [row] => Current::ranked(row, target~)
    _ => raise uncaptured(target)
  }
}

///|
/// A flow as the ledger holds it now, read once: its definition, and its
/// steps (the route and each state on it) and script (the actions and the
/// outcome it expects), each by its SHA-256, so a change to anything else
/// keeps the verdict; and why it can take no verdict now, or ""
/// (`replayed`).
priv struct Ledger {
  definition : Definition
  current : Current
  missing : String
}

///|
/// The flow `flow` of the repository at `root` as its ledger holds it now.
/// `known` is its definition when already read.
async fn Ledger::read(
  root : String,
  flow : String,
  known? : Definition,
) -> Ledger raise Declined {
  guard root != "" &&
    flow != "" &&
    flow
    .iter()
    .all(c => (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-') else {
    raise Declined("找不到项目的 trot-cli 流程")
  }
  let definition = match known {
    Some(known) => known
    None => definition(root, flow)
  }
  let script = match definition.script {
    "" => ""
    path if !path.contains("..") =>
      hex(
        @crypto.sha256(
          @fs.read_binary(root + "/" + path) catch {
            _ => raise Declined("找不到流程 \{flow} 的脚本")
          },
        ),
      )
    _ => ""
  }
  {
    definition,
    current: {
      covers: {
        "steps": hex(
          @crypto.sha256(
            @utf8.encode(Json::array(definition.steps).stringify()),
          ),
        ),
        "script": script,
      },
      source: head(root),
    },
    missing: replayed(root, flow, definition.bound),
  }
}

///|
/// What the flow `subject` is now, or why it can take no request or verdict,
/// with what to do: it stands only on the target the ledger binds it to
/// now, replayed on that target's device (`replayed`, ADR 0007).
fn Ledger::stands(self : Ledger, subject : Subject) -> Current raise Declined {
  let bound = self.definition.target
  guard bound != "" else { raise Declined(self.missing) }
  subject.targeted()
  guard subject is Flow(target~, ..) && bound == target else {
    let was = match subject {
      Flow(target~, ..) => target
      _ => ""
    }
    raise Declined(
      "流程的目标平台从\{@review.target_label(was)}变为\{@review.target_label(bound)}：请在新目标的宿主上重放后再认可",
    )
  }
  guard self.missing == "" else { raise Declined(self.missing) }
  self.current
}

///|
/// What a subject the store keeps is now, read once from the store, or from
/// the ledger for a flow; else it is refused with what to do.
async fn now(store : @db.Store, subject : Subject) -> Current {
  match subject {
    Visual(..) =>
      reading(store, tx => {
        subject.targeted()
        latest(tx, subject)
      })
    Flow(project~, flow~, ..) =>
      Ledger::read(reading(store, tx => root_of(tx, project)), flow).stands(
        subject,
      )
  }
}

///|
/// The subject a browser or agent names: a version by its ID, else a
/// project's flow, on the target its ledger binds it to, with what it is
/// now, read once. One that can take no verdict now is refused, with what
/// to do.
async fn named(
  store : @db.Store,
  version : Int32?,
  project : String,
  flow : String,
) -> (Subject, Current) {
  match version {
    Some(id) =>
      reading(store, tx => {
        let subject = of_version(tx, id)
        let gone = retirement(tx, subject)
        guard gone == "" else { raise Declined(gone) }
        (subject, latest(tx, subject))
      })
    None => {
      let ledger = Ledger::read(
        reading(store, tx => root_of(tx, project)),
        flow,
      )
      let subject = Flow(project~, flow~, target=ledger.definition.target)
      (subject, ledger.stands(subject))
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
/// A verdict as the store keeps it, with whether its signature, its owner
/// and its chain verify.
priv struct Kept {
  id : Int32
  /// The subject's key, as the store keeps it.
  key : String
  text : String
  /// The statement's fields.
  fields : Map[String, Json]
  assertion : Assertion
  /// The group statement its assertion signed, "" when it signed `text`
  /// itself (ADR 0005).
  signed : String
  at : String
  mut verified : Bool
}

///|
/// Why `kept` no longer covers its subject, which is `now`, or "" while it
/// does.
fn Kept::stale(
  self : Kept,
  tx : @db.Tx,
  now : Result[Current, String],
) -> String raise {
  match now {
    Ok(current) =>
      reason(
        tx,
        self.fields.get("covers").unwrap_or(Json::null()),
        current.covers,
      )
    Err(why) => why
  }
}

///|
/// An agent's request as the store keeps it.
priv struct Asked {
  id : Int32
  key : String
  subject : Json
  note : String
  at : String
  /// Why its agent withdrew it, "" while it stands.
  withdrawn : String
}

///|
/// An agent's retirement of a visual subject the app no longer draws: its
/// versions so far leave the wall while it `holds`, and what was asked of
/// it before stands superseded, with why. A newer version brings it back.
priv struct Retirement {
  /// `已退役：` and the agent's reason.
  why : String
  at : String
  holds : Bool
}

///|
/// Every verdict, each checked, and every request: where each subject
/// stands is read from it (`Record::standing`).
priv struct Record {
  verdicts : Array[Kept]
  requests : Array[Asked]
  /// The latest retirement of each subject, by its key.
  retirements : Map[String, Retirement]
  /// The statement of each subject's pending decision, by its key: never a
  /// verdict.
  pending : Map[String, Map[String, Json]]
}

///|
/// The store's verdicts and requests, each verdict's chain checked against
/// the verdicts before it and its signature against the owner's key: only
/// for subjects of `kind`, `visual` or `flow`, or "" for all, as a verdict
/// about another kind is left unverified.
async fn record(
  store : @db.Store,
  kind~ : String = "",
) -> Record raise @db.StoreError {
  let (verdicts, keys, requests, retirements, pending) = store.read(tx => {
    let keys : Map[String, Bytes] = Map([])
    for row in tx.query("SELECT credential,key FROM owners", []) {
      keys[row.text(0)] = row.blob(1)
    }
    let verdicts : Array[Kept] = []
    for
      row in tx.query(
        "SELECT id,subject,statement,credential,authenticator,client,signature,at,signed FROM verdicts ORDER BY id",
        [],
      ) {
      let text = row.text(2)
      verdicts.push({
        id: row.int(0),
        key: row.text(1),
        text,
        fields: match (@json.parse(text) catch { _ => Json::null() }) {
          Object(o) => o
          _ => Map([])
        },
        assertion: {
          credential: row.text(3),
          authenticator: row.blob(4),
          client: row.blob(5),
          signature: row.blob(6),
        },
        signed: row.text(8),
        at: row.text(7),
        verified: false,
      })
    }
    let requests : Array[Asked] = []
    for
      r in tx.query(
        "SELECT r.id,r.subject,r.note,r.at,coalesce(w.reason,'') FROM requests r LEFT JOIN withdrawals w ON w.request=r.id ORDER BY r.id",
        [],
      ) {
      requests.push({
        id: r.int(0),
        key: r.text(1),
        subject: @json.parse(r.text(1)) catch {
          _ => Json::null()
        },
        note: r.text(2),
        at: r.text(3),
        withdrawn: r.text(4),
      })
    }
    let pending : Map[String, Map[String, Json]] = Map([])
    for row in tx.query("SELECT subject,statement FROM pending", []) {
      if (@json.parse(row.text(1)) catch { _ => Json::null() }) is Object(o) {
        pending[row.text(0)] = o
      }
    }
    (verdicts, keys, requests, retirements(tx), pending)
  })
  let chain : Map[String, String] = Map([])
  // Each assertion checked once: a group's signs each of its members.
  let checked : Map[String, Bool] = Map([])
  for v in verdicts {
    let wanted = kind == "" ||
      (
        v.fields.get("subject") is Some(Object(s)) &&
        s.get("kind") == Some(Json::string(kind))
      )
    // A statement of a verdict, about the subject the row is kept under,
    // signed itself or listed in the group signed.
    let stated = v.fields.get("moonlight") == Some(Json::string("verdict/1")) &&
      v.fields.get("subject").map(s => s.stringify()) == Some(v.key) &&
      (v.signed == "" || in_group(v.signed, v.text))
    let message = if v.signed == "" { v.text } else { v.signed }
    let signed = match keys.get(v.assertion.credential) {
      Some(owner) if wanted && stated => {
        let a = v.assertion
        let once = [
          a.credential,
          @base64.encode(a.authenticator),
          @base64.encode(a.client),
          @base64.encode(a.signature),
          message,
        ].join("\n")
        match checked.get(once) {
          Some(ok) => ok
          None => {
            let ok = a.verifies(owner, message) catch { _ => false }
            checked[once] = ok
            ok
          }
        }
      }
      _ => false
    }
    let chained = v.fields.get("previous") ==
      Some(Json::string(chain.get(v.key).unwrap_or("")))
    chain[v.key] = digest(v.text)
    v.verified = signed && chained
  }
  { verdicts, requests, retirements, pending, }
}

///|
/// Why `request` stands no more for having been withdrawn, or asked before
/// its subject was retired, or "".
fn Record::ended(self : Record, request : Asked) -> String {
  if request.withdrawn != "" {
    return "已撤回：\{request.withdrawn}"
  }
  match self.retirements.get(request.key) {
    Some(retirement) if request.at <= retirement.at => retirement.why
    _ => ""
  }
}

///|
/// Where `subject` stands with its owner, `now` being what it is now, or
/// why it can take nothing, which supersedes it. Its latest verified verdict
/// decides: an approval of what it no longer is reopens it, with why; else
/// the latest request since. `version` is the version shown, for a visual
/// subject, whose approval of another version leaves it to its requests.
/// A retired subject stands superseded, but where the owner approved it: a
/// verdict stands as given.
fn Record::standing(
  self : Record,
  tx : @db.Tx,
  subject : Subject,
  version : Int32,
  now : Result[Current, String],
) -> @review.Standing raise {
  if now is Err(why) {
    return Superseded(why)
  }
  let key = subject.key()
  // A decision waiting for the passkey is shown as such, never as a verdict:
  // a visual one only beside the version it decided.
  if self.pending.get(key) is Some(p) &&
    p.get("decision") is Some(String(decision)) {
    match p.get("covers") {
      Some(Object(o)) if o.get("version") is Some(Number(n, ..)) =>
        if n.to_int() == version {
          return Pending(decision)
        }
      _ => return Pending(decision)
    }
  }
  let gone = gone(self.retirements, key)
  let latest = self.verdicts
    .iter()
    .filter(v => v.verified && v.key == key)
    .last()
  if latest is Some(v) && v.fields.get("decision") == Some("approve") {
    let stale = v.stale(tx, now)
    match v.fields.get("covers") {
      // A version's verdict names the one it saw; a flow's names none.
      Some(Object(o)) if o.get("version") is Some(Number(n, ..)) =>
        if n.to_int() == version {
          return Approved(v.at)
        } else if stale != "" && gone == "" {
          return Reopened(stale)
        }
      _ if stale == "" => return Approved(v.at)
      _ if gone == "" => return Reopened(stale)
      _ => ()
    }
  }
  if gone != "" {
    return Superseded(gone)
  }
  let since = latest.map(v => v.at).unwrap_or("")
  match
    self.requests
    .iter()
    .filter(r => r.key == key && r.at > since && self.ended(r) == "")
    .last() {
    Some(r) => Requested(r.note)
    None => Open
  }
}
