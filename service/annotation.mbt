///|
fn identity(tx : @db.Tx) -> String raise {
  tx.query("SELECT uuid FROM identity", [])[0].text(0)
}

///|
pub async fn annotation(
  db : String,
  id : String,
  expected : String,
  png : String,
) -> @core.Answer {
  with_store(db, store => {
    let result = store.read(tx => {
      let uuid = identity(tx)
      if expected != "" && uuid != expected {
        return None
      }
      guard tx.query(
          (
            #|SELECT project,screen,h.id,revision,digest,a.id,x,y,body,png FROM annotations a
            #|JOIN history h ON a.version=h.id JOIN images USING(digest) WHERE cast(a.id AS TEXT)=?
          ),
          [Text(id)],
        )
        is [row] else {
        return None
      }
      let data : Json = {
        "store": uuid,
        "project": row.text(0),
        "screen": row.text(1),
        "version": row.int(2),
        "revision": row.int(3),
        "digest": row.text(4),
        "annotation": row.int(5),
        "x": row.double(6),
        "y": row.double(7),
        "text": row.text(8),
      }
      Some((data, row.blob(9)))
    })
    guard result is Some((data, bytes)) else {
      return @core.Answer::usage("unknown store or annotation")
    }
    if png != "" {
      @fs.write_binary(png, bytes, create_mode=CreateNew, permission=0o600) catch {
        _ => return @core.Answer::usage("supply a new writable PNG path")
      }
    }
    Receipt(body=data.stringify())
  })
}
