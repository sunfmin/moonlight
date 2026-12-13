///|
/// Turns one live frame into a version: a deliberate capture, the only way a
/// frame outlives its session (ADR 0003). `png` is the frame the provider
/// took at `state`, its SceneState, with the `digest` it said the PNG has
/// ("" for none); `latest` is the latest state seen of the session. It goes
/// through ingest's save, so an unchanged frame reuses the screen's current
/// version, and its target and eligibility are judged by the profile's rule
/// (ADR 0007).
pub async fn capture(
  db : String,
  project : String,
  screen : String,
  png : Bytes,
  state : Json,
  digest~ : String = "",
  latest? : Json,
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
  with_store(db, store => {
    let root = store.read(tx => root_of(tx, project))
    let revision = if root == "" { "" } else { head(root) }
    let lock = store_lock(db)
    defer lock.close()
    let (versions, changed) = store.write(dry_run=false, tx => {
      save(tx, project, [
        (shot, assess(shot, state, digest~, latest?, revision~)),
      ])
    })
    let receipt : Json = {
      "project": project,
      "versions": versions,
      "changed": changed,
    }
    Receipt(body=receipt.stringify())
  })
}
