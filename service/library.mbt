///|
/// A read returns metadata in reverse submission order, preserving the
/// screen order within a submission, each version with whether it is its
/// subject's current one and where its subject stands. Fetch original bytes
/// on demand.
async fn library(store : @db.Store) -> Json raise @db.StoreError {
  let record = record(store, kind="visual")
  store.read(tx => {
    let events : Map[Int32, Array[@review.Event]] = Map([])
    for
      row in tx.query(
        "SELECT annotation,state,detail,at FROM events ORDER BY rowid",
        [],
      ) {
      events
      .get_or_init(row.int(0), () => [])
      .push({ state: row.text(1), detail: row.text(2), at: row.text(3), })
    }
    let notes : Map[Int32, Array[@review.Annotation]] = Map([])
    for
      row in tx.query(
        (
          #|SELECT version,a.id,x,y,width,height,body,response,saved,coalesce(d.checkout,b.checkout,''),
          #|coalesce(attempt,0),coalesce(issue,0),coalesce(action,''),coalesce(failure,''),
          #|coalesce(progress,'') FROM annotations a
          #|JOIN history h ON h.id=a.version LEFT JOIN bindings b USING(project)
          #|LEFT JOIN deliveries d ON d.annotation=a.id ORDER BY a.id
        ),
        [],
      ) {
      let id = row.int(0)
      notes
      .get_or_init(id, () => [])
      .push({
        id: row.int(1),
        x: row.double(2),
        y: row.double(3),
        width: row.double(4),
        height: row.double(5),
        text: row.text(6),
        response: row.text(7),
        saved: row.text(8),
        checkout: row.text(9),
        attempt: row.int(10),
        issue: row.int(11),
        action: row.text(12),
        failure: row.text(13),
        progress: row.text(14),
        events: events.get(row.int(1)).unwrap_or([]),
        status: if row.text(7) != "" {
          "handled"
        } else if row.int(10) == 0 {
          "local"
        } else if row.text(13) != "" {
          "failed"
        } else if row.int(11) == 0 {
          "pending"
        } else if row.text(14) is ("working" | "landing") {
          "in_progress"
        } else {
          "delivered"
        },
      })
    }
    let discussions = discussions(tx)
    let rows = tx.query(
      "SELECT id,digest,source,provenance,eligibility,project,screen,revision,submission,submitted,favourite,approved,coalesce(b.checkout,''),coalesce(s.reason,''),scenario,variant,target,row_number() OVER (PARTITION BY project,screen,scenario,variant,target ORDER BY \{ranking}) FROM history LEFT JOIN bindings b USING(project) LEFT JOIN sources s USING(project) ORDER BY submission DESC,id",
      [],
    )
    let subject = (row : @moondb.Row) => {
      Visual(
        project=row.text(5),
        screen=row.text(6),
        scenario=row.text(14),
        variant=row.text(15),
        target=row.text(16),
      )
    }
    // What each subject is now, from its current version, or why it can
    // take nothing.
    let nows : Map[String, Result[Current, String]] = Map([])
    for row in rows {
      if row.int(17) == 1 {
        let subject = subject(row)
        nows[subject.key()] = Ok(
          {
            subject.targeted()
            Current::ranked(row, target=row.text(16))
          },
        ) catch {
          Declined(why) => Err(why)
          e => raise e
        }
      }
    }
    let versions : Array[@review.Version] = []
    for row in rows {
      let subject = subject(row)
      let now = nows.get(subject.key()).unwrap_or(Err(""))
      versions.push({
        id: row.int(0),
        project: row.text(5),
        checkout: row.text(12),
        reason: row.text(13),
        screen: row.text(6),
        digest: row.text(1),
        revision: row.int(7),
        submission: row.int(8),
        submitted: row.text(9),
        favourite: row.int(10) == 1,
        approved: row.int(11) == 1,
        scenario: row.text(14),
        variant: row.text(15),
        source: row.text(2),
        target: row.text(16),
        eligibility: row.text(4),
        observation: @review.observation_of(Json::string(row.text(3))),
        current: row.int(17) == 1 && row.text(4) != @review.live_capture,
        standing: record.standing(tx, subject, row.int(0), now),
        annotations: notes.get(row.int(0)).unwrap_or([]),
        discussions: discussions.get(row.int(0)).unwrap_or([]),
      })
    }
    { "versions": versions, "cursor": tx.cursor() }
  })
}

///|
/// The original PNG of `digest`.
fn image(store : @db.Store, digest : String) -> @core.Answer raise {
  let png = store.read(tx => {
    match tx.query("SELECT png FROM images WHERE digest=?", [Text(digest)]) {
      [image] => Some(image.blob(0))
      _ => None
    }
  })
  guard png is Some(png) else { raise Declined("unknown image") }
  Image(png~)
}
