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
fn review(store : @db.Store, json : Json) -> @core.Answer raise {
  let edit : @review.Edit = @json.from_json(json) catch {
    _ => raise Declined("invalid review")
  }
  let (valid, changed) = store.write(dry_run=false, tx => apply_edit(tx, edit))
  if valid {
    receipt(changed)
  } else {
    @core.Answer::usage("invalid version, point or annotation")
  }
}

///|
fn apply_edit(tx : @db.Tx, edit : @review.Edit) -> Bool raise {
  match edit {
    Favourite(version, value) => {
      guard tx.query("SELECT favourite FROM versions WHERE id=?", [Int(version)])
        is [row] else {
        return false
      }
      if (row.int(0) == 1) != value {
        tx.execute("UPDATE versions SET favourite=? WHERE id=?", [
          Int(if value { 1 } else { 0 }),
          Int(version),
        ])
        tx.change(
          kind="favourite",
          id=version.to_string(),
          from=Some(ToJson::to_json(!value)),
          to=Some(ToJson::to_json(value)),
        )
      }
    }
    Pin(version, x, y, text, token) => {
      guard @review.valid_mark(x, y, 0, 0) &&
        @review.valid_note(text) &&
        token != "" &&
        tx.query("SELECT 1 FROM history WHERE id=?", [Int(version)]) is [_] else {
        return false
      }
      return note(tx, version, x, y, 0, 0, text, token) is Some(_)
    }
  }
  true
}

///|
/// A repeated token returns the saved note's ID only for the same note.
fn note(
  tx : @db.Tx,
  version : Int32,
  x : Double,
  y : Double,
  width : Double,
  height : Double,
  text : String,
  token : String,
) -> Int32? raise {
  let fields : Array[@moondb.Value] = [
    Int(version),
    Double(x),
    Double(y),
    Double(width),
    Double(height),
    Text(text),
    Text(token),
  ]
  match
    tx.query(
      "INSERT INTO annotations(version,x,y,width,height,body,token,saved) VALUES (?,?,?,?,?,?,?,strftime('%Y-%m-%dT%H:%M:%fZ','now')) ON CONFLICT(token) DO NOTHING RETURNING id",
      fields,
    ) {
    [added] => {
      let to : Map[String, Json] = {
        "version": Json::number(version.to_double()),
        "x": Json::number(x),
        "y": Json::number(y),
        "text": Json::string(text),
      }
      if width > 0 {
        to["width"] = Json::number(width)
        to["height"] = Json::number(height)
      }
      tx.change(
        kind="annotation",
        id=added.int(0).to_string(),
        from=None,
        to=Some(Json::object(to)),
      )
      Some(added.int(0))
    }
    _ =>
      match
        tx.query(
          "SELECT id FROM annotations WHERE version=? AND x=? AND y=? AND width=? AND height=? AND body=? AND token=?",
          fields,
        ) {
        [kept] => Some(kept.int(0))
        _ => None
      }
  }
}
