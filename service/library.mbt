///|
/// A read returns metadata in reverse submission order, preserving the
/// screen order within a submission. Fetch original bytes on demand.
pub async fn library(db : String) -> Json raise @db.StoreError {
  let store = @db.open(db, migrations=@core.migrations)
  defer store.close()
  store.read(tx => {
    let versions : Array[@review.Version] = []
    for
      row in tx.query(
        "SELECT id,project,screen,digest,revision,submission,submitted FROM history ORDER BY submission DESC,id",
        [],
      ) {
      versions.push({
        id: row.int(0),
        project: row.text(1),
        screen: row.text(2),
        digest: row.text(3),
        revision: row.int(4),
        submission: row.int(5),
        submitted: row.text(6),
      })
    }
    { "versions": versions, "cursor": tx.cursor() }
  })
}

///|
pub async fn image(db : String, digest : String) -> Bytes? raise @db.StoreError {
  let store = @db.open(db, migrations=@core.migrations)
  defer store.close()
  store.read(tx => {
    match tx.query("SELECT png FROM images WHERE digest=?", [Text(digest)]) {
      [image] => Some(image.blob(0))
      _ => None
    }
  })
}
