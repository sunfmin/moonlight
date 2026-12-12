///|
fn event(
  tx : @db.Tx,
  id : Int32,
  state : String,
  detail~ : String = "",
) -> Unit raise {
  tx.execute("INSERT INTO events(annotation,state,detail) VALUES(?,?,?)", [
    Int(id),
    Text(state),
    Text(detail),
  ])
  tx.change(
    kind="delivery",
    id=id.to_string(),
    from=None,
    to=Some({ "state": state, "detail": detail }),
  )
}

///|
/// Compare the displayed attempt so two retries of one failure queue only once.
fn enqueue(tx : @db.Tx, id : Int32, attempt : Int32) -> EditResult raise {
  let rows = if attempt == 0 {
    tx.query(
      (
        #|INSERT OR IGNORE INTO deliveries(annotation,checkout)
        #|SELECT a.id,b.checkout FROM annotations a JOIN history h ON a.version=h.id
        #|JOIN bindings b USING(project) WHERE a.id=? AND a.response='' RETURNING annotation
      ),
      [Int(id)],
    )
  } else {
    tx.query(
      (
        #|UPDATE deliveries SET attempt=attempt+1,failure='' WHERE annotation=? AND attempt=?
        #|AND failure<>'' AND issue=0 AND annotation IN (SELECT id FROM annotations WHERE response='')
        #|RETURNING annotation
      ),
      [Int(id), Int(attempt)],
    )
  }
  if rows.is_empty() {
    return Applied
  }
  event(tx, id, "pending")
  Queued(id)
}

///|
pub async fn bind(
  db : String,
  project : String,
  checkout : String?,
) -> @core.Answer {
  if checkout is Some(name) &&
    (
      name == "" ||
      name.has_prefix("-") ||
      !name
      .iter()
      .all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '-' | '_' | '.'))
    ) {
    return @core.Answer::usage("expected a checkout name")
  }
  with_store(db, store => {
    let (_, changed) = store.write(dry_run=false, tx => {
      let old = tx
        .query("SELECT checkout FROM bindings WHERE project=?", [Text(project)])
        .last()
        .map(r => r.text(0))
      if old != checkout {
        match checkout {
          Some(name) =>
            tx.execute("INSERT OR REPLACE INTO bindings VALUES(?,?)", [
              Text(project),
              Text(name),
            ])
          None =>
            tx.execute("DELETE FROM bindings WHERE project=?", [Text(project)])
        }
        tx.change(
          kind="binding",
          id=project,
          from=old.map(Json::string),
          to=checkout.map(Json::string),
        )
      }
    })
    receipt(changed)
  })
}
