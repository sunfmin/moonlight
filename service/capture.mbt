///|
/// Turns one live frame into a version: a deliberate capture, the only way a
/// frame outlives its session (ADR 0003). `png` is the frame the provider
/// took at `observation`, its SceneState. It goes through ingest's save, so
/// an unchanged frame reuses the screen's current version.
pub async fn capture(
  db : String,
  project : String,
  screen : String,
  png : Bytes,
  observation : Json,
) -> @core.Answer {
  guard project.trim() != "" && screen.trim() != "" else {
    return invalid("name the project and the screen")
  }
  guard observation is Object(o) &&
    o.get("scenario") is Some(String(scenario)) &&
    o.get("variant") is Some(variant) else {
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
      save(tx, project, [shot], {
        scenario,
        variant: @review.variant_label(variant),
        revision,
        observation: observation.stringify(),
      })
    })
    let receipt : Json = {
      "project": project,
      "versions": versions,
      "changed": changed,
    }
    Receipt(body=receipt.stringify())
  })
}
