///|
fn receipt(changed : Bool) -> @core.Answer {
  let json : Json = { "changed": changed }
  Receipt(body=json.stringify())
}

///|
fn respond(
  store : @db.Store,
  id : String,
  response : String,
  dry_run : Bool,
) -> @core.Answer raise @db.StoreError {
  guard response.trim() != "" else {
    return @core.Answer::usage("write a response")
  }
  let (found, changed) = store.write(dry_run~, tx => {
    guard tx.query(
        "SELECT response FROM annotations WHERE CAST(id AS TEXT)=?",
        [Text(id)],
      )
      is [row] else {
      return false
    }
    let before = row.text(0)
    if before != response {
      tx.execute("UPDATE annotations SET response=? WHERE id=?", [
        Text(response),
        Text(id),
      ])
      tx.change(
        kind="response",
        id~,
        from=Some(ToJson::to_json(before)),
        to=Some(ToJson::to_json(response)),
      )
    }
    true
  })
  if found {
    receipt(changed)
  } else {
    @core.Answer::usage("unknown annotation, read feedback for its id")
  }
}

///|
pub async fn review(db : String, json : Json) -> @core.Answer {
  let edit : @review.Edit = @json.from_json(json) catch {
    _ => return @core.Answer::usage("invalid review")
  }
  with_store(db, store => {
    let mut queued = 0
    let (ok, changed) = store.write(dry_run=false, tx => {
      let queue = (id, attempt) => if enqueue(tx, id, attempt) { queued = id }
      if edit is Send(id, attempt) {
        queue(id, attempt)
        return true
      }
      apply_edit(tx, edit, id => queue(id, 0))
    })
    if queued != 0 {
      let result : Json = { "changed": true, "annotation": queued }
      Receipt(body=result.stringify())
    } else if ok {
      receipt(changed)
    } else {
      @core.Answer::usage("invalid version, point or annotation")
    }
  })
}

///|
fn apply_edit(
  tx : @db.Tx,
  edit : @review.Edit,
  queue : (Int32) -> Unit raise,
) -> Bool raise {
  let version = match edit {
    Send(_, _) => return false
    Favourite(id, _) | Approve(id, _) | Pin(id, _, _, _, _) => id
  }
  guard tx.query("SELECT favourite,approved FROM versions WHERE id=?", [
      Int(version),
    ])
    is [row] else {
    return false
  }
  match edit {
    Send(_, _) => return false
    Favourite(_, value) | Approve(_, value) => {
      let (field, old) = if edit is Favourite(_, _) {
        ("favourite", row.int(0))
      } else {
        ("approved", row.int(1))
      }
      if (old == 1) != value {
        tx.execute("UPDATE versions SET \{field}=? WHERE id=?", [
          Int(if value { 1 } else { 0 }),
          Int(version),
        ])
        tx.change(
          kind=field,
          id=version.to_string(),
          from=Some(ToJson::to_json(!value)),
          to=Some(ToJson::to_json(value)),
        )
      }
    }
    Pin(_, x, y, text, token) => {
      guard x >= 0 &&
        y >= 0 &&
        x <= 1 &&
        y <= 1 &&
        text.trim() != "" &&
        text.length() <= 500 &&
        token != "" else {
        return false
      }
      let fields : Array[@moondb.Value] = [
        Int(version),
        Double(x),
        Double(y),
        Text(text),
        Text(token),
      ]
      match
        tx.query(
          "INSERT INTO annotations(version,x,y,body,token,saved) VALUES (?,?,?,?,?,strftime('%Y-%m-%dT%H:%M:%fZ','now')) ON CONFLICT(token) DO NOTHING RETURNING id",
          fields,
        ) {
        [added] => {
          tx.change(
            kind="annotation",
            id=added.int(0).to_string(),
            from=None,
            to=Some({ "version": version, "x": x, "y": y, "text": text }),
          )
          queue(added.int(0))
        }
        _ =>
          return !tx
            .query(
              "SELECT id FROM annotations WHERE version=? AND x=? AND y=? AND body=? AND token=?",
              fields,
            )
            .is_empty()
      }
    }
  }
  true
}
