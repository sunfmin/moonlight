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
          #|SELECT version,a.id,x,y,body,response,saved,coalesce(d.checkout,b.checkout,''),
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
        text: row.text(4),
        response: row.text(5),
        saved: row.text(6),
        checkout: row.text(7),
        attempt: row.int(8),
        issue: row.int(9),
        action: row.text(10),
        failure: row.text(11),
        progress: row.text(12),
        events: events.get(row.int(1)).unwrap_or([]),
        status: if row.text(5) != "" {
          "handled"
        } else if row.int(8) == 0 {
          "local"
        } else if row.text(11) != "" {
          "failed"
        } else if row.int(9) == 0 {
          "pending"
        } else if row.text(12) is ("working" | "landing") {
          "in_progress"
        } else {
          "delivered"
        },
      })
    }
    let rows = tx.query(
      "SELECT id,project,screen,digest,revision,submission,submitted,favourite,approved,coalesce(b.checkout,''),coalesce(s.reason,''),scenario,variant,source,target,eligibility,provenance,row_number() OVER (PARTITION BY project,screen,scenario,variant,target ORDER BY \{ranking}) FROM history LEFT JOIN bindings b USING(project) LEFT JOIN sources s USING(project) ORDER BY submission DESC,id",
      [],
    )
    let subject = (row : @moondb.Row) => {
      Visual(
        project=row.text(1),
        screen=row.text(2),
        scenario=row.text(11),
        variant=row.text(12),
        target=row.text(14),
      )
    }
    // What each subject is now, from its current version, or why it can
    // take nothing.
    let nows : Map[String, Result[Current, String]] = Map([])
    for row in rows {
      if row.int(17) == 1 {
        let subject = subject(row)
        let (version, digest, source, provenance, eligibility, target) = (
          row.int(0),
          row.text(3),
          row.text(13),
          row.text(16),
          row.text(15),
          row.text(14),
        )
        nows[subject.key()] = Ok(
          {
            subject.targeted()
            Current::ranked(
              version~,
              digest~,
              source~,
              provenance~,
              eligibility~,
              target~,
            )
          },
        ) catch {
          Declined(why) => Err(why)
        }
      }
    }
    let versions : Array[@review.Version] = []
    for row in rows {
      let subject = subject(row)
      let now = nows.get(subject.key()).unwrap_or(Err(""))
      versions.push({
        id: row.int(0),
        project: row.text(1),
        checkout: row.text(9),
        reason: row.text(10),
        screen: row.text(2),
        digest: row.text(3),
        revision: row.int(4),
        submission: row.int(5),
        submitted: row.text(6),
        favourite: row.int(7) == 1,
        approved: row.int(8) == 1,
        scenario: row.text(11),
        variant: row.text(12),
        source: row.text(13),
        target: row.text(14),
        eligibility: row.text(15),
        observation: @review.observation_of(Json::string(row.text(16))),
        current: row.int(17) == 1,
        standing: record.standing(tx, subject, row.int(0), now),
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
