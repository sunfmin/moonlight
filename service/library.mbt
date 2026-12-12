///|
/// A read returns metadata in reverse submission order, preserving the
/// screen order within a submission. Fetch original bytes on demand.
fn library(store : @db.Store) -> Json raise @db.StoreError {
  store.read(tx => {
    let notes : Map[Int32, Array[@review.Annotation]] = Map([])
    for
      row in tx.query(
        "SELECT version,id,x,y,body,response FROM annotations ORDER BY id",
        [],
      ) {
      let id = row.int(0)
      if !notes.contains(id) {
        notes[id] = []
      }
      notes[id].push({
        id: row.int(1),
        x: row.double(2),
        y: row.double(3),
        text: row.text(4),
        response: row.text(5),
      })
    }
    let versions : Array[@review.Version] = []
    for
      row in tx.query(
        "SELECT id,project,screen,digest,revision,submission,submitted,favourite,approved FROM history ORDER BY submission DESC,id",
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
        favourite: row.int(7) == 1,
        approved: row.int(8) == 1,
        annotations: notes.get(row.int(0)).unwrap_or([]),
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
