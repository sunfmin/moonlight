///|
/// Every discussion, by the version it is pinned to, each with its entries
/// in the order written: what `feedback` and `discussion` answer (ADR
/// 0010). A forwarded discussion's entry names the delivery of its
/// annotation.
fn discussions(tx : @db.Tx) -> Map[Int32, Array[@review.Discussion]] raise {
  let entries : Map[Int32, Array[@review.Entry]] = Map([])
  for
    row in tx.query(
      (
        #|SELECT e.id,discussion,kind,text,agent,session,proposal,"commit",after,e.annotation,
        #|coalesce(d.checkout,''),coalesce(d.issue,0),at FROM entries e
        #|LEFT JOIN deliveries d ON d.annotation=e.annotation ORDER BY e.id
      ),
      [],
    ) {
    entries
    .get_or_init(row.int(1), () => [])
    .push({
      id: row.int(0),
      kind: row.text(2),
      text: row.text(3),
      agent: row.text(4),
      session: row.text(5),
      proposal: row.int(6),
      commit: row.text(7),
      after: row.int(8),
      annotation: row.int(9),
      checkout: row.text(10),
      issue: row.int(11),
      at: row.text(12),
    })
  }
  let kept : Map[Int32, Array[@review.Discussion]] = Map([])
  for
    row in tx.query("SELECT id,version,marks,at FROM discussions ORDER BY id", []) {
    let marks : Array[@review.Mark] = @json.from_json(@json.parse(row.text(2))) catch {
      _ => []
    }
    kept
    .get_or_init(row.int(1), () => [])
    .push({
      id: row.int(0),
      version: row.int(1),
      marks,
      at: row.text(3),
      entries: entries.get(row.int(0)).unwrap_or([]),
    })
  }
  kept
}

///|
/// The marks of a selection `json` lists, `{"x", "y", "width", "height",
/// "text"}` each, a point with no width or height and a mark with no words
/// with no text; none when one of them is not a mark on the frame.
fn marks_of(json : Json) -> Array[@review.Mark]? {
  guard json is Array(items) && !items.is_empty() else { return None }
  let marks = []
  for item in items {
    guard item is Object(o) else { return None }
    let number = (key : String) => {
      match o.get(key) {
        Some(Number(n, ..)) => Some(n)
        None => Some(0.0)
        _ => None
      }
    }
    let text = match o.get("text") {
      Some(String(text)) => text.trim().to_owned()
      _ => ""
    }
    guard number("x") is Some(x) &&
      number("y") is Some(y) &&
      number("width") is Some(width) &&
      number("height") is Some(height) &&
      @review.valid_mark(x, y, width, height) &&
      text.length() <= 500 else {
      return None
    }
    marks.push(({ x, y, width, height, text, } : @review.Mark))
  }
  Some(marks)
}

///|
/// A fraction or a size as the context writes it: at most four decimals.
fn decimal(value : Double, places~ : Double = 10000.0) -> String {
  ((value * places).round() / places).to_string()
}

///|
/// `text` quoted for a POSIX shell.
fn quoted(text : String) -> String {
  "'" + text.replace_all(old="'", new="'\\''") + "'"
}

///|
/// A mark as `moonlight image` takes it: `--box x,y,w,h` or `--point x,y`.
fn mark_option(m : @review.Mark) -> String {
  if m.width == 0.0 {
    "--point \{decimal(m.x)},\{decimal(m.y)}"
  } else {
    "--box \{decimal(m.x)},\{decimal(m.y)},\{decimal(m.width)},\{decimal(m.height)}"
  }
}

///|
/// The controls of `inspection` that a mark hits, in scene points on a
/// scene `w` by `h` points: those holding a point, or meeting a box.
fn hits(
  inspection : Json,
  m : @review.Mark,
  w : Double,
  h : Double,
) -> Array[@wire.Control] {
  let (x, y, mw, mh) = (m.x * w, m.y * h, m.width * w, m.height * h)
  @wire.controls_of(inspection).filter(c => {
    match c.rect {
      Some(r) if m.width > 0.0 =>
        r.x < x + mw && x < r.x + r.width && r.y < y + mh && y < r.y + r.height
      _ => c.holds(x, y)
    }
  })
}

///|
/// What the owner hands an agent: a context, in Markdown, of the selection
/// `marks` on the live capture `version`, for discussion `discussion`, to
/// find its way from and to record back into (ADR 0010). `session` is the
/// live session's `{"inspection", "target", "runtime"}`, which name the
/// target and runtime where the frame's observation does not.
priv struct Context {
  project : String
  origin : String
  root : String
  commit : String
  screen : String
  state : Json
  version : Int32
  discussion : Int32
  marks : Array[@review.Mark]
  session : Json
  db : String
}

///|
fn Context::markdown(self : Context) -> String {
  let shown = @wire.state_of(self.state)
  let at = (key : String) => {
    match self.session {
      Object(o) => o.get(key).unwrap_or(Json::null())
      _ => Json::null()
    }
  }
  let observation = match @review.observation_of(self.state) {
    Object(o) => o
    _ => Map([])
  }
  let target = @review.target_key(
    observation.get("target").unwrap_or(at("target")),
  )
  let observed = if observation.contains("runtime") {
    Json::object(observation)
  } else {
    { "runtime": at("runtime") }
  }
  let runtime = match @review.host_label(observed) {
    "" => "unknown"
    label => label
  }
  let (w, h) = (shown.width, shown.height)
  let d = self.discussion
  let run = (args : String) => {
    "`\{@core.binary} \{args} --db \{quoted(self.db)}`"
  }
  let lines = [
    "# Moonlight context: discussion \{d}",
    "",
    "The owner selected part of a live screen in Moonlight and is handing it to you to talk about. Moonlight runs on this machine: run the commands below here.",
    "",
    "- Project: \{self.project}",
    "- Repository: origin `\{self.origin}`, local root `\{if self.root == "" { "unknown" } else { self.root }}`, commit `\{if self.commit == "" { "unknown" } else { self.commit }}`",
    "- Scene: \{self.screen} (scenario `\{shown.scenario}`), variant `\{@review.variant_label(shown.variant)}`, \{decimal(w, places=10)}×\{decimal(h, places=10)} points",
    "- Target: \{@review.target_label(target)} (`\{target}`); runtime: \{runtime}",
    "- Version: \{self.version}, captured from the frame the owner marked; history only, never approved",
    "",
    "## Selection",
    "",
  ]
  for i, m in self.marks {
    let place = if m.width == 0.0 {
      "Point at (\{decimal(m.x * w, places=10)}, \{decimal(m.y * h, places=10)}) points; x \{decimal(m.x)}, y \{decimal(m.y)} of the frame"
    } else {
      "Box from (\{decimal(m.x * w, places=10)}, \{decimal(m.y * h, places=10)}) points, \{decimal(m.width * w, places=10)}×\{decimal(m.height * h, places=10)} points; x \{decimal(m.x)}, y \{decimal(m.y)}, width \{decimal(m.width)}, height \{decimal(m.height)} of the frame"
    }
    lines.push("\{i + 1}. \{place}.")
    if m.text != "" {
      lines.push("   The owner wrote: \"\{m.text}\"")
    }
    let hit = hits(at("inspection"), m, w, h)
    if hit.is_empty() {
      lines.push("   It hits no control the provider reported.")
    }
    for c in hit {
      lines.push(
        "   - Hits `\{c.semantic}`: \"\{c.label}\", traits \{c.traits.join(", ")}",
      )
    }
  }
  let options = self.marks.map(mark_option).join(" ")
  lines.append([
    "",
    "## Picture",
    "",
    "The frame, each selection drawn and numbered as above:",
    "",
    run(
      "image \{self.version} \{options} --out /tmp/moonlight-discussion-\{d}.png",
    ),
    "",
    "## Record back into discussion \{d}",
    "",
    "Moonlight keeps what comes of this conversation on discussion \{d}, pinned to the selection, so the owner can later see it there. Write one entry per proposal you make, one per decision the owner takes and one per commit, and a summary when the conversation ends; not one per message.",
    "",
    "- A proposal: " +
    run(
      "discuss \{d} proposal \"<the way to do it>\" --agent <you> --session <your session log>",
    ),
    "- A decision: " +
    run(
      "discuss \{d} decision \"<what the owner chose, and why>\" --proposal <its proposal's entry ID> --agent <you> --session <your session log>",
    ),
    "- A commit: " +
    run(
      "discuss \{d} change \"<what was done>\" --commit <sha> --after <version ID of a capture after the change> --agent <you> --session <your session log>",
    ),
    "- The end of the conversation: " +
    run(
      "discuss \{d} summary \"<where the discussion stands>\" --agent <you> --session <your session log>",
    ),
    "",
    "`<you>` names you, such as `claude-code`; `--session` is the path of your session's log, so the whole conversation can be found from it (leave it out if you have none); `--after` only when a version shows the change. Each command answers the entry's ID. A decision is your report of the owner's words, shown as «Agent 记录», never the owner's verdict. Read the discussion back with \{run("discussion \{d}")}.",
  ])
  lines.join("\n") + "\n"
}

///|
/// Keeps the frozen frame `f` as a live capture and opens a discussion
/// pinned to the selection `marks` on it, never delivered, and answers the
/// context to copy for an agent, with the version and the discussion (ADR
/// 0010). `session` is the live session's `{"inspection", "target",
/// "runtime"}` at the frame.
async fn context(
  store : @db.Store,
  db : String,
  f : @core.Frozen,
  marks : Json,
  session : Json,
) -> @core.Answer {
  guard marks_of(marks) is Some(marks) else {
    raise Declined("a selection is points or boxes on the frame")
  }
  let (version, discussion, root) = keep_frozen(store, db, f, (tx, version) => {
    let id = tx.query(
      "INSERT INTO discussions(version,marks) VALUES (?,?) RETURNING id",
      [Int(version), Text(ToJson::to_json(marks).stringify())],
    )[0].int(0)
    tx.change(
      kind="discussion",
      id=id.to_string(),
      from=None,
      to=Some({ "version": version, "marks": ToJson::to_json(marks) }),
    )
    (version, id, root_of(tx, f.project))
  })
  let markdown = Context::markdown({
    project: f.project,
    origin: f.origin,
    root,
    commit: if root == "" {
      ""
    } else {
      head(root)
    },
    screen: f.screen,
    state: body(f.state),
    version,
    discussion,
    marks,
    session,
    db,
  })
  let receipt : Json = {
    "project": f.project,
    "version": version,
    "discussion": discussion,
    "markdown": markdown,
  }
  Receipt(body=receipt.stringify())
}

///|
/// The discussion `id` as `feedback` answers it, with its project and
/// screen.
fn discussion(store : @db.Store, id : String) -> @core.Answer raise {
  let found = store.read(tx => {
    guard tx.query(
        "SELECT d.id,version,project,screen FROM discussions d JOIN history h ON h.id=d.version WHERE cast(d.id AS TEXT)=?",
        [Text(id)],
      )
      is [row] else {
      return None
    }
    let kept = discussions(tx).get(row.int(1)).unwrap_or([])
    kept
    .iter()
    .find_first(d => d.id == row.int(0))
    .map(d => (row.text(2), row.text(3), d))
  })
  guard found is Some((project, screen, d)) else {
    raise Declined("unknown discussion, read feedback for its id")
  }
  let answer : Json = {
    "project": project,
    "screen": screen,
    "discussion": ToJson::to_json(d),
  }
  Receipt(body=answer.stringify())
}

///|
/// The kinds of entry an agent writes.
let entry_kinds : Array[String] = ["summary", "proposal", "decision", "change"]

///|
/// The number `text` writes, or none.
fn number(text : String) -> Double? {
  match (@json.parse(text) catch { _ => Json::null() }) {
    Number(n, ..) => Some(n)
    _ => None
  }
}

///|
/// A positive whole ID given as text, 0 for "", none for anything else.
fn id_of(text : String) -> Int32? {
  guard text != "" else { return Some(0) }
  match number(text) {
    Some(n) if n >= 1.0 && n < 2147483647.0 && n.to_int().to_double() == n =>
      Some(n.to_int())
    _ => None
  }
}

///|
/// Appends an agent's entry to the discussion `id`: a summary, a proposal,
/// a decision (the agent's report of the owner's choice, of the proposal
/// `proposal` when given), or a change, which carries its `commit` and may
/// name the version captured after it, `after` (ADR 0010).
fn discuss(
  store : @db.Store,
  id : String,
  kind : String,
  text : String,
  agent : String,
  session : String,
  commit : String,
  after : String,
  proposal : String,
) -> @core.Answer raise {
  guard entry_kinds.contains(kind) else {
    raise Declined("the kind is one of \{entry_kinds.join(", ")}")
  }
  guard text.trim() != "" && text.length() <= 4000 else {
    raise Declined("write the entry, at most 4000 characters")
  }
  guard agent.trim() != "" else { raise Declined("name yourself: --agent") }
  guard kind == "change" || (commit == "" && after == "") else {
    raise Declined("only a change carries --commit and --after")
  }
  guard kind != "change" || commit.trim() != "" else {
    raise Declined("a change carries its commit: --commit <sha>")
  }
  guard kind == "decision" || proposal == "" else {
    raise Declined("only a decision names its --proposal")
  }
  guard id_of(id) is Some(discussion) &&
    discussion > 0 &&
    id_of(after) is Some(after) &&
    id_of(proposal) is Some(proposal) else {
    raise Declined("IDs are positive whole numbers")
  }
  let (entry, _) = store.write(dry_run=false, tx => {
    guard tx.query("SELECT 1 FROM discussions WHERE id=?", [Int(discussion)])
      is [_] else {
      raise Declined("unknown discussion, read feedback for its id")
    }
    guard after == 0 ||
      tx.query("SELECT 1 FROM versions WHERE id=?", [Int(after)]) is [_] else {
      raise Declined("unknown --after version, read feedback for its id")
    }
    guard proposal == 0 ||
      tx.query(
        "SELECT 1 FROM entries WHERE id=? AND discussion=? AND kind='proposal'",
        [Int(proposal), Int(discussion)],
      )
      is [_] else {
      raise Declined("--proposal names no proposal of this discussion")
    }
    let entry = tx.query(
      "INSERT INTO entries(discussion,kind,text,agent,session,proposal,\"commit\",after) VALUES (?,?,?,?,?,?,?,?) RETURNING id",
      [
        Int(discussion),
        Text(kind),
        Text(text),
        Text(agent.trim().to_owned()),
        Text(session),
        Int(proposal),
        Text(commit.trim().to_owned()),
        Int(after),
      ],
    )[0].int(0)
    tx.change(
      kind="entry",
      id=entry.to_string(),
      from=None,
      to=Some({
        "discussion": discussion,
        "kind": kind,
        "text": text,
        "agent": agent,
      }),
    )
    entry
  })
  let answer : Json = { "discussion": discussion, "entry": entry }
  Receipt(body=answer.stringify())
}

///|
/// Turns the discussion `id` into a feedback annotation on its version,
/// over its selection (the box around all its marks), queued for the
/// project's checkout and delivered as any other (ADR 0002), and adds the
/// entry that points at it. Forwarded again, it keeps nothing more.
async fn forward(
  store : @db.Store,
  db : String,
  id : String,
  text : String,
) -> @core.Answer {
  guard id_of(id) is Some(discussion) && discussion > 0 else {
    raise Declined("unknown discussion, read feedback for its id")
  }
  let words = "\{text.trim()}\n（讨论 #\{discussion}：moonlight discussion \{discussion}）"
  guard text.trim() != "" && @review.valid_note(words) else {
    raise Declined("write the feedback, at most 450 characters")
  }
  let found = store.read(tx => {
    tx
    .query(
      "SELECT project,version,marks FROM discussions d JOIN history h ON h.id=d.version WHERE d.id=?",
      [Int(discussion)],
    )
    .map(r => (r.text(0), r.int(1), r.text(2)))
  })
  guard found is [(project, version, marks)] else {
    raise Declined("unknown discussion, read feedback for its id")
  }
  let marks : Array[@review.Mark] = @json.from_json(@json.parse(marks)) catch {
    _ => []
  }
  guard !marks.is_empty() else {
    raise Declined("the discussion marks nothing")
  }
  let x = marks.fold(init=1.0, (a, m) => Double::min(a, m.x))
  let y = marks.fold(init=1.0, (a, m) => Double::min(a, m.y))
  let right = marks.fold(init=0.0, (a, m) => Double::max(a, m.x + m.width))
  let bottom = marks.fold(init=0.0, (a, m) => Double::max(a, m.y + m.height))
  let (width, height) = if right - x > 0.0 && bottom - y > 0.0 {
    (right - x, bottom - y)
  } else {
    (0.0, 0.0)
  }
  let lock = store_lock(db)
  defer lock.close()
  reconcile(store, project)
  let ((annotation, (checkout, reason)), _) = store.write(dry_run=false, tx => {
    let token = "discussion-\{discussion}"
    let annotation = match
      tx.query("SELECT id FROM annotations WHERE token=?", [Text(token)]) {
      [kept] => kept.int(0)
      _ => {
        let (_, added) = note(tx, version, x, y, width, height, words, token)
        tx.execute(
          "INSERT INTO entries(discussion,kind,text,agent,annotation) VALUES (?,'feedback',?,?,?)",
          [Int(discussion), Text(words), Text(@core.binary), Int(added)],
        )
        added
      }
    }
    (annotation, destination(tx, project))
  })
  let answer : Json = {
    "discussion": discussion,
    "annotation": annotation,
    "checkout": checkout,
    "reason": reason,
  }
  Receipt(body=answer.stringify())
}

///|
/// A mark as `moonlight image` takes it, `x,y` or `x,y,w,h`, in fractions
/// from the top left; none when it is not one on the picture.
fn picture_mark(text : String, at : Int32) -> Drawn? {
  let parts = []
  for part in text.split(",") {
    guard number(part.trim().to_owned()) is Some(n) else { return None }
    parts.push(n)
  }
  let (x, y, width, height) = match parts {
    [x, y] => (x, y, 0.0, 0.0)
    [x, y, w, h] if w > 0.0 && h > 0.0 => (x, y, w, h)
    _ => return None
  }
  guard @review.valid_mark(x, y, width, height) else { return None }
  Some({ x, y, width, height, number: at, })
}

///|
/// Writes the PNG of version `version` to `out`, with each mark in `marks`
/// drawn and numbered in the order given; the original bytes when none.
/// Nothing drawn is kept (ADR 0010).
async fn picture(
  store : @db.Store,
  version : String,
  out : String,
  marks : FixedArray[String],
) -> @core.Answer {
  guard id_of(version) is Some(id) && id > 0 else {
    raise Declined("unknown version, read feedback for its id")
  }
  guard out != "" else { raise Declined("name the PNG to write: --out") }
  let drawn = []
  for i, m in marks {
    guard picture_mark(m, i + 1) is Some(d) else {
      raise Declined(
        "`\{m}`: a box is --box x,y,w,h and a point --point x,y, in fractions of the picture from its top left",
      )
    }
    drawn.push(d)
  }
  let png = store.read(tx => {
    tx
    .query(
      "SELECT png FROM versions JOIN images USING(digest) WHERE versions.id=?",
      [Int(id)],
    )
    .map(r => r.blob(0))
  })
  guard png is [png] else {
    raise Declined("unknown version, read feedback for its id")
  }
  let bytes = if drawn.is_empty() {
    png
  } else {
    guard draw_notes(png, drawn) is Some(bytes) else {
      raise Declined("the version's picture is not a PNG")
    }
    bytes
  }
  @fs.write_binary(out, bytes, create_mode=CreateOrTruncate, permission=0o600) catch {
    _ => raise Declined("cannot write \{out}")
  }
  let answer : Json = { "version": id, "out": out, "marks": drawn.length() }
  Receipt(body=answer.stringify())
}
