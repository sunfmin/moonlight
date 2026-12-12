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
        #|INSERT OR IGNORE INTO deliveries(annotation,checkout,origin)
        #|SELECT a.id,b.checkout,CASE WHEN s.mode='auto' THEN s.origin ELSE '' END
        #|FROM annotations a JOIN history h ON a.version=h.id JOIN bindings b USING(project)
        #|LEFT JOIN sources s USING(project) WHERE a.id=? AND a.response='' RETURNING annotation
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
  if checkout is Some(name) && !valid_name(name) {
    return @core.Answer::usage("expected a checkout name")
  }
  with_store(db, store => {
    let lock = store_lock(db)
    defer lock.close()
    let (_, changed) = store.write(dry_run=false, tx => {
      let mode = if checkout is None { "off" } else { "manual" }
      let old = tx
        .query("SELECT mode FROM sources WHERE project=?", [Text(project)])
        .last()
        .map(r => Json::string(r.text(0)))
      tx.execute(
        "INSERT INTO sources(project,mode) VALUES(?,?) ON CONFLICT(project) DO UPDATE SET mode=excluded.mode",
        [Text(project), Text(mode)],
      )
      tx.change(kind="mode", id=project, from=old, to=Some(Json::string(mode)))
      route(
        tx,
        project,
        checkout.unwrap_or(""),
        if checkout is None {
          "已关闭自动投递，请用 moonlight bind 恢复"
        } else {
          ""
        },
      )
    })
    receipt(changed)
  })
}
