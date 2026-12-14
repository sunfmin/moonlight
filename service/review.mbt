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
async fn review(store : @db.Store, db : String, json : Json) -> @core.Answer {
  let edit : @review.Edit = @json.from_json(json) catch {
    _ => raise Declined("invalid review")
  }
  let lock = store_lock(db)
  defer lock.close()
  // Only a valid, new pin or a deliberate send may initiate registration.
  let projects = store.read(tx => {
    let rows = match edit {
      Pin(version, x, y, text, token) => {
        guard @review.valid_mark(x, y, 0, 0) &&
          @review.valid_note(text) &&
          token != "" else {
          return []
        }
        tx.query(
          "SELECT project,EXISTS(SELECT 1 FROM annotations WHERE token=?) FROM history WHERE id=?",
          [Text(token), Int(version)],
        )
      }
      Send(id, attempt) =>
        tx.query(
          (
            #|SELECT project,0 FROM annotations a JOIN history h ON a.version=h.id
            #|LEFT JOIN deliveries d ON d.annotation=a.id WHERE a.id=? AND a.response=''
            #|AND coalesce(d.attempt,0)=? AND (d.annotation IS NULL OR d.failure<>'')
          ),
          [Int(id), Int(attempt)],
        )
      _ => []
    }
    rows.map(r => (r.text(0), r.int(1)))
  })
  if projects is [(project, duplicate)] {
    if duplicate == 0 {
      reconcile(store, project)
    }
  } else if edit is Pin(_, _, _, _, _) {
    return @core.Answer::usage("invalid version, point or annotation")
  }
  let (result, changed) = store.write(dry_run=false, tx => apply_edit(tx, edit))
  match result {
    Queued(id) => {
      let json : Json = { "changed": true, "annotation": id }
      Receipt(body=json.stringify())
    }
    Applied => receipt(changed)
    Invalid => @core.Answer::usage("invalid version, point or annotation")
  }
}

///|
priv enum EditResult {
  Invalid
  Applied
  Queued(Int32)
}

///|
fn apply_edit(tx : @db.Tx, edit : @review.Edit) -> EditResult raise {
  match edit {
    Send(id, attempt) => return enqueue(tx, id, attempt)
    Favourite(version, value) => {
      guard tx.query("SELECT favourite FROM versions WHERE id=?", [Int(version)])
        is [row] else {
        return Invalid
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
    Pin(version, x, y, text, token) =>
      return note(tx, version, x, y, 0, 0, text, token).0
  }
  Applied
}

///|
/// Keeps one note on `version`, marking a point or a box, and queues it for
/// its project's checkout, with its id. The same `token` again keeps
/// nothing more: the same note answers Applied, another one Invalid.
fn note(
  tx : @db.Tx,
  version : Int32,
  x : Double,
  y : Double,
  width : Double,
  height : Double,
  text : String,
  token : String,
) -> (EditResult, Int32) raise {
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
      (enqueue(tx, added.int(0), 0), added.int(0))
    }
    _ =>
      match
        tx.query(
          "SELECT id FROM annotations WHERE version=? AND x=? AND y=? AND width=? AND height=? AND body=? AND token=?",
          fields,
        ) {
        [kept] => (Applied, kept.int(0))
        _ => (Invalid, 0)
      }
  }
}
