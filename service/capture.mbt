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
  let lock = store_lock(db)
  defer lock.close()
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
/// One note of a frozen live frame, as the browser made it: a point, or a
/// box from it, and its text, with the token that keeps a retry from
/// keeping it twice.
priv struct LiveNote {
  x : Double
  y : Double
  width : Double
  height : Double
  text : String
  token : String
}

///|
/// The notes `json` lists, `{"x", "y", "width", "height", "text",
/// "token"}` each, a point with no width or height; none when one of them
/// is not a note that can be kept.
fn live_notes(json : Json) -> Array[LiveNote]? {
  guard json is Array(items) && !items.is_empty() else { return None }
  let notes = []
  for item in items {
    guard item is Object(o) else { return None }
    let number = (key : String) => {
      match o.get(key) {
        Some(Number(n, ..)) => Some(n)
        None => Some(0.0)
        _ => None
      }
    }
    guard number("x") is Some(x) &&
      number("y") is Some(y) &&
      number("width") is Some(width) &&
      number("height") is Some(height) &&
      o.get("text") is Some(String(text)) &&
      o.get("token") is Some(String(token)) &&
      token != "" &&
      @review.valid_mark(x, y, width, height) &&
      @review.valid_note(text) else {
      return None
    }
    notes.push({ x, y, width, height, text, token, })
  }
  Some(notes)
}

///|
/// The repository the provider named as its app's source: its Git `origin`
/// and local `root`, the root checked against the origin; else, with no
/// root or another repository there, the Factorium checkout whose
/// repository has that origin. None when neither is found here.
async fn live_source(url : String, root : String) -> Repository? {
  let key = origin(root, url) catch { _ => return None }
  if root != "" &&
    (Some(repository(root)) catch { _ => None }) is Some(repo) &&
    repo.key == key {
    return Some(repo)
  }
  let entries = checkouts() catch { _ => return None }
  for c in entries {
    if c.repository() is Some(repo) && repo.key == key {
      return Some(repo)
    }
  }
  None
}

///|
/// Files the notes made on one frozen live frame, in one submission (ADR
/// 0009): the frame becomes a version of `screen`, the scene's title, under
/// `project`, the app's project as the provider answered it, matched by
/// name and made when none has it; every note is kept on that version. The
/// source the provider answered, `origin` and `root`, becomes the project's
/// source, from which its checkout is found or registered and the notes
/// delivered (ADR 0002). A project that stays unbound keeps them.
async fn annotate(
  store : @db.Store,
  db : String,
  project : String,
  url : String,
  root : String,
  screen : String,
  png : Bytes,
  state : Json,
  digest~ : String,
  latest~ : Json,
  notes : Json,
) -> @core.Answer {
  guard project.trim() != "" && screen.trim() != "" else {
    return invalid("the provider names no project, or the scene no title")
  }
  guard live_notes(notes) is Some(notes) else {
    raise Declined("each note needs a point or a box on the frame, and text")
  }
  guard state is Object(o) &&
    o.get("scenario") is Some(String(_)) &&
    o.get("variant") is Some(_) else {
    return invalid("the frame names no scenario or variant")
  }
  guard Shot::of(screen, png) is Some(shot) else {
    return invalid("the provider's frame is not a PNG")
  }
  let source = match live_source(url, root) {
    Some(repo) => Found(repo)
    None => Unknown
  }
  let revision = match source {
    Found(repo) => head(repo.root)
    _ => ""
  }
  let lock = store_lock(db)
  defer lock.close()
  store.write(dry_run=false, tx => remember(tx, project, source, true))
  |> ignore
  reconcile(store, project)
  let ((versions, ids, (checkout, reason)), _) = store.write(dry_run=false, tx => {
    let versions = save(tx, project, [
      (shot, assess(shot, state, digest~, latest~, revision~)),
    ])
    guard versions is [Object(v)] && v.get("id") is Some(Number(id, ..)) else {
      raise Declined("the frame was not kept")
    }
    let ids = []
    for n in notes {
      guard note(tx, id.to_int(), n.x, n.y, n.width, n.height, n.text, n.token)
        is (Queued(_) | Applied) else {
        raise Declined("a note's token was used for another note")
      }
      ids.push(
        tx.query("SELECT id FROM annotations WHERE token=?", [Text(n.token)])[0].int(
          0,
        ),
      )
    }
    (versions, ids, destination(tx, project))
  })
  let receipt : Json = {
    "project": project,
    "versions": Json::array(versions),
    "annotations": Json::array(ids.map(i => Json::number(i.to_double()))),
    "checkout": checkout,
    "reason": reason,
  }
  Receipt(body=receipt.stringify())
}
