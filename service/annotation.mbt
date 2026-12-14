///|
fn identity(tx : @db.Tx) -> String raise {
  tx.query("SELECT uuid FROM identity", [])[0].text(0)
}

///|
/// One annotation as feedback data, with the store's identity: its number
/// on its version, its shape and its place in words. Its original PNG is
/// written to `png`, and the version's picture with each of its notes
/// drawn and numbered to `marked`, each a new file, unless that is "".
async fn annotation(
  store : @db.Store,
  db : String,
  id : String,
  png : String,
  marked : String,
) -> @core.Answer {
  let result = store.read(tx => {
    guard tx.query(
        (
          #|SELECT project,screen,h.id,revision,digest,a.id,x,y,width,height,body FROM annotations a
          #|JOIN history h ON a.version=h.id WHERE cast(a.id AS TEXT)=?
        ),
        [Text(id)],
      )
      is [row] else {
      return None
    }
    // Numbered on the version as the studio numbers them: by id.
    let notes = tx
      .query(
        "SELECT id,x,y,width,height FROM annotations WHERE version=? ORDER BY id",
        [Int(row.int(2))],
      )
      .mapi((i, n) => {
        (
          n.int(0),
          {
            x: n.double(1),
            y: n.double(2),
            width: n.double(3),
            height: n.double(4),
            number: i + 1,
          },
        )
      })
    let (x, y, width, height) = (
      row.double(6),
      row.double(7),
      row.double(8),
      row.double(9),
    )
    let number = match notes.search_by(n => n.0 == row.int(5)) {
      Some(i) => i + 1
      None => 0
    }
    let data : Json = {
      "store": identity(tx),
      "project": row.text(0),
      "screen": row.text(1),
      "version": row.int(2),
      "revision": row.int(3),
      "digest": row.text(4),
      "annotation": row.int(5),
      "number": number,
      "x": x,
      "y": y,
      "width": width,
      "height": height,
      "place": @review.place(x, y, width, height),
      "text": row.text(10),
    }
    Some((data, row.int(2), notes.map(n => n.1)))
  })
  guard result is Some((data, version, notes)) else {
    raise Declined("unknown annotation, read feedback for its id")
  }
  // Only what is written is read, verified (ADR 0011).
  let bytes = if png != "" || marked != "" {
    version_original(store, db, version).unwrap_or(b"")
  } else {
    b""
  }
  if png != "" {
    @fs.write_binary(png, bytes, create_mode=CreateNew, permission=0o600) catch {
      _ => raise Declined("supply a new writable PNG path")
    }
  }
  if marked != "" {
    guard draw_notes(bytes, notes) is Some(drawn) else {
      raise Declined("the version's picture is not a PNG")
    }
    @fs.write_binary(marked, drawn, create_mode=CreateNew, permission=0o600) catch {
      _ => raise Declined("supply a new writable PNG path for --marked")
    }
  }
  Receipt(body=data.stringify())
}
