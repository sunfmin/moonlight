///|
/// Turns one live frame into a version: a deliberate capture, the only way a
/// frame outlives its session (ADR 0003). `png` is the frame the provider
/// took at `state`, its SceneState, with the `digest` it said the PNG has
/// ("" for none); `latest` is the latest state seen of the session. It goes
/// through ingest's save, so an unchanged frame reuses the screen's current
/// version, and its target and eligibility are judged by the profile's rule
/// (ADR 0007).
async fn capture(
  store : @db.Store,
  db : String,
  project : String,
  screen : String,
  png : Bytes,
  state : Json,
  digest~ : String,
  latest~ : Json,
) -> @core.Answer {
  guard project.trim() != "" && screen.trim() != "" else {
    return invalid("name the project and the screen")
  }
  guard state is Object(o) &&
    o.get("scenario") is Some(String(_)) &&
    o.get("variant") is Some(_) else {
    return invalid("the frame names no scenario or variant")
  }
  guard Shot::of(screen, png) is Some(shot) else {
    return invalid("the provider's frame is not a PNG")
  }
  let root = store.read(tx => root_of(tx, project))
  let revision = if root == "" { "" } else { head(root) }
  Images::beside(db).keep(shot)
  let (versions, changed) = store.write(dry_run=false, tx => {
    save(tx, project, [(shot, assess(shot, state, digest~, latest~, revision~))])
  })
  let receipt : Json = {
    "project": project,
    "versions": versions,
    "changed": changed,
  }
  Receipt(body=receipt.stringify())
}

///|
/// The point, or the box from it, that `item` marks on the frame, `{"x",
/// "y", "width", "height", "text"}`, a point with no width or height, with
/// its text as given, "" for none; none when it is not a mark on the frame.
fn mark_of(item : Json) -> @review.Mark? {
  guard item is Object(o) else { return None }
  let number = (key : String) => {
    match o.get(key) {
      Some(Number(n, ..)) => Some(n)
      None => Some(0.0)
      _ => None
    }
  }
  let text = match o.get("text") {
    Some(String(text)) => text
    None => ""
    _ => return None
  }
  guard number("x") is Some(x) &&
    number("y") is Some(y) &&
    number("width") is Some(width) &&
    number("height") is Some(height) &&
    @review.valid_mark(x, y, width, height) else {
    return None
  }
  Some({ x, y, width, height, text, })
}

///|
/// The notes `json` lists, each a mark (`mark_of`) with its words and the
/// token that keeps a retry from keeping it twice; none when one of them
/// is not a note that can be kept.
fn live_notes(json : Json) -> Array[(@review.Mark, String)]? {
  guard json is Array(items) && !items.is_empty() else { return None }
  let notes = []
  for item in items {
    guard mark_of(item) is Some(mark) &&
      @review.valid_note(mark.text) &&
      item is Object(o) &&
      o.get("token") is Some(String(token)) &&
      token != "" else {
      return None
    }
    notes.push((mark, token))
  }
  Some(notes)
}

///|
/// A provider's local repository is usable only when its Git origin matches.
async fn live_source(url : String, root : String) -> Repository? {
  let key = origin(root, url) catch { _ => return None }
  if root != "" &&
    (Some(repository(root)) catch { _ => None }) is Some(repo) &&
    repo.key == key {
    return Some(repo)
  }
  None
}

///|
/// Keeps the frozen frame `f` as a live capture, in the transaction where
/// `keep` keeps what was made on it, given the version's ID, and answers
/// what `keep` answers. The frame becomes a version of `f.screen`, the
/// scene's title, under `f.project`, the app's project as the provider
/// answered it, matched by name and made when none has it; a frame already
/// captured, `f.version`, is not captured again. It is history only: never
/// current, never approved, and it reopens no approval (ADR 0010). The
/// provider's verified repository gives the project its local source.
async fn[T] keep_frozen(
  store : @db.Store,
  db : String,
  f : @core.Frozen,
  keep : (@db.Tx, Int32) -> T raise,
) -> T {
  guard f.project.trim() != "" && f.screen.trim() != "" else {
    raise Declined("the provider names no project, or the scene no title")
  }
  let state = body(f.state)
  guard state is Object(o) &&
    o.get("scenario") is Some(String(_)) &&
    o.get("variant") is Some(_) else {
    raise Declined("the frame names no scenario or variant")
  }
  guard Shot::of(f.screen, f.png) is Some(shot) else {
    raise Declined("the provider's frame is not a PNG")
  }
  let source = match live_source(f.origin, f.root) {
    Some(repo) => Found(repo)
    None => Unknown
  }
  let revision = match source {
    Found(repo) => head(repo.root)
    _ => ""
  }
  Images::beside(db).keep(shot)
  store.write(dry_run=false, tx => {
    remember(tx, f.project, source, true)
    let kept = tx.query(
      "SELECT id FROM history WHERE id=? AND project=? AND eligibility=?",
      [Int(f.version), Text(f.project), Text(@review.live_capture)],
    )
    let id = match kept {
      [row] => row.int(0)
      _ => {
        let provenance = assess(
          shot,
          state,
          digest=f.digest,
          latest=body(f.latest),
          revision~,
        )
        let versions = save(tx, f.project, [
          (shot, { ..provenance, eligibility: @review.live_capture, }),
        ])
        guard versions is [Object(v)] && v.get("id") is Some(Number(id, ..)) else {
          raise Declined("the frame was not kept")
        }
        id.to_int()
      }
    }
    keep(tx, id)
  }).0
}

///|
/// Files the notes made on one frozen live frame, in one submission (ADR
/// 0009), kept on its live capture (`keep_frozen`).
async fn annotate(
  store : @db.Store,
  db : String,
  f : @core.Frozen,
  notes : Json,
) -> @core.Answer {
  guard live_notes(notes) is Some(notes) else {
    raise Declined("each note needs a point or a box on the frame, and text")
  }
  let (id, ids) = keep_frozen(store, db, f, (tx, id) => {
    let ids = []
    for n in notes {
      let (m, token) = n
      guard note(tx, id, m.x, m.y, m.width, m.height, m.text, token)
        is Some(kept) else {
        raise Declined("a note's token was used for another note")
      }
      ids.push(kept)
    }
    (id, ids)
  })
  let receipt : Json = {
    "project": f.project,
    "version": id,
    "annotations": Json::array(ids.map(i => Json::number(i.to_double()))),
  }
  Receipt(body=receipt.stringify())
}
