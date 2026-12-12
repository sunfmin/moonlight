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
  try {
    let store = @db.open(db, migrations=@core.migrations)
    defer store.close()
    let (ok, changed) = store.write(dry_run=false, tx => apply_edit(tx, edit))
    if ok {
      receipt(changed)
    } else {
      @core.Answer::usage("invalid version, point or annotation")
    }
  } catch {
    error => refused(error, db)
  }
}

///|
fn apply_edit(tx : @db.Tx, edit : @review.Edit) -> Bool raise {
  let version = match edit {
    Favourite(id, _) | Approve(id, _) | Pin(id, _, _, _, _) => id
  }
  guard tx.query("SELECT favourite,approved FROM versions WHERE id=?", [
      Int(version),
    ])
    is [row] else {
    return false
  }
  match edit {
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
          "INSERT INTO annotations(version,x,y,body,token) VALUES (?,?,?,?,?) ON CONFLICT(token) DO NOTHING RETURNING id",
          fields,
        ) {
        [added] =>
          tx.change(
            kind="annotation",
            id=added.int(0).to_string(),
            from=None,
            to=Some({ "version": version, "x": x, "y": y, "text": text }),
          )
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
