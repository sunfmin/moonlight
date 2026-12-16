///|
/// Which versions a read of the library answers.
priv enum Scope {
  /// Every version: `moonlight feedback`.
  Every
  /// The projects, each with its cover, and only the versions the studio's
  /// lists show across projects: each cover, and each version that is a
  /// favourite or has a note or a discussion. `GET /library`.
  Overview
  /// Every version of one project: the studio opened on it.
  Project(String)
}

///|
/// The scope `GET /library` asks for: the project `project`, else that of
/// version `version` (0 for none), else the overview.
fn scope(store : @db.Store, project : String, version : Int32) -> Scope raise {
  if version > 0 {
    let found = store.read(tx => {
      tx.query("SELECT project FROM history WHERE id=?", [Int(version)])
    })
    return Project(if found is [row] { row.text(0) } else { "" })
  }
  if project != "" {
    Project(project)
  } else {
    Overview
  }
}

///|
/// A read returns metadata in reverse submission order, preserving the
/// screen order within a submission, each version with whether it is its
/// subject's current one and where its subject stands, as far as `scope`
/// reaches. Fetch original bytes on demand.
async fn library(
  store : @db.Store,
  scope~ : Scope = Every,
) -> Json raise @db.StoreError {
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
    // take nothing; and its newest version a live capture is not, which
    // says whether a retirement of it holds.
    let nows : Map[String, Result[Current, String]] = Map([])
    let newest : Map[String, Int32] = Map([])
    for row in rows {
      if row.text(4) != @review.live_capture {
        let key = subject(row).key()
        if newest.get(key).unwrap_or(0) < row.int(0) {
          newest[key] = row.int(0)
        }
      }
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
    // Each project as the overview lists it, in order of its latest
    // submission, its cover that submission's first version.
    let projects : Array[@review.Listing] = []
    let listed : Map[String, @review.Listing] = Map([])
    for row in rows {
      let listing = listed.get_or_init(row.text(5), () => {
        let listing : @review.Listing = {
          project: row.text(5),
          checkout: row.text(12),
          reason: row.text(13),
          cover: row.int(0),
          submission: row.int(8),
          submitted: row.text(9),
          versions: 0,
          batch: 0,
        }
        projects.push(listing)
        listing
      })
      listing.versions += 1
      if row.int(8) == listing.submission {
        listing.batch += 1
      }
    }
    let covers = projects.map(p => p.cover)
    let shown = (row : @moondb.Row) => {
      match scope {
        Every => true
        Project(name) => row.text(5) == name
        Overview =>
          covers.contains(row.int(0)) ||
          row.int(10) == 1 ||
          notes.contains(row.int(0)) ||
          discussions.contains(row.int(0))
      }
    }
    let versions : Array[@review.Version] = []
    for row in rows {
      if !shown(row) {
        continue
      }
      let subject = subject(row)
      let now = nows.get(subject.key()).unwrap_or(Err(""))
      let newest = newest.get(subject.key()).unwrap_or(0)
      let gone = match record.retirements.get(subject.key()) {
        Some(retirement) => retirement.holds(newest) != ""
        None => false
      }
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
        current: row.int(17) == 1 &&
        row.text(4) != @review.live_capture &&
        !gone,
        standing: record.standing(tx, subject, row.int(0), now, newest~),
        annotations: notes.get(row.int(0)).unwrap_or([]),
        discussions: discussions.get(row.int(0)).unwrap_or([]),
      })
    }
    guard scope is Overview else {
      return { "versions": versions, "cursor": tx.cursor() }
    }
    { "projects": projects, "versions": versions, "cursor": tx.cursor() }
  })
}

///|
/// The versions whose picture is `digest`, named for a refusal: `version 12
/// (Atlas / Lake v3)`. A digest no version has is refused as unknown.
fn pictured(store : @db.Store, digest : String) -> String raise {
  let named = store.read(tx => {
    tx
    .query(
      "SELECT id,project,screen,revision FROM history WHERE digest=? ORDER BY id",
      [Text(digest)],
    )
    .map(named_version)
  })
  guard !named.is_empty() else { raise Declined("unknown image") }
  named.join(", ")
}

///|
/// The original PNG of `digest`, verified as it is read, or with
/// `thumbnail` its thumbnail, made when missing (ADR 0011).
async fn image(
  store : @db.Store,
  db : String,
  digest : String,
  thumbnail~ : Bool,
) -> @core.Answer {
  let what = pictured(store, digest)
  let images = Images::beside(db)
  Image(
    png=if thumbnail {
      images.thumbnail(digest, what)
    } else {
      images.original(digest, what)
    },
  )
}

///|
/// A version as a refusal names it, from a row that begins `id, project,
/// screen, revision`: `version 12 (Atlas / Lake v3)`.
fn named_version(row : @moondb.Row) -> String raise {
  "version \{row.int(0)} (\{row.text(1)} / \{row.text(2)} v\{row.int(3)})"
}

///|
/// The original of version `id`, verified as it is read (ADR 0011), or
/// none when there is no such version.
async fn version_original(store : @db.Store, db : String, id : Int32) -> Bytes? {
  let rows = store.read(tx => {
    tx.query(
      "SELECT id,project,screen,revision,digest FROM history WHERE id=?",
      [Int(id)],
    )
  })
  guard rows is [row] else { return None }
  Some(Images::beside(db).original(row.text(4), named_version(row)))
}
