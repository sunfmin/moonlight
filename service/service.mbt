///|
/// Answers every command: the one function the binary carries a `Request` to.
/// It opens the store at `db` on this machine, migrating it, answers the
/// request from it, and holds nothing after. A read answers in one
/// transaction (`store.read`), a write in one `BEGIN IMMEDIATE` transaction
/// that records each change (`store.write`).
pub async fn handle(
  request : @core.Request,
  db~ : String,
  expected~ : String = "",
  repo~ : String = "",
) -> @core.Answer {
  with_store(db, store => {
    if expected != "" && store.read(identity) != expected {
      return @core.Answer::usage("wrong store")
    }
    match request {
      Ingest(project~, shots~, dry_run~, scenario~, variant~) =>
        ingest(store, db, project, shots, dry_run, repo, scenario~, variant~)
      Feedback => Receipt(body=library(store).stringify())
      Handle(id~, response~, dry_run~) => respond(store, id, response, dry_run)
      Doctor => Doctor(findings=[])
      Changes(since~) => {
        let (changes, cursor) = store.changes(since)
        Changes(
          changes=FixedArray::from_array(
            changes.map(change => change.stringify()),
          ),
          cursor~,
        )
      }
      Db(Export) => {
        let dump = store.dump()
        if dump is Object(o) && o.get("tables") is Some(Object(tables)) {
          for table in ["sources", "deliveries"] {
            if tables.get(table) is Some(Array(rows)) {
              for row in rows {
                if row is Object(fields) {
                  fields.remove("root")
                  fields.remove("origin")
                }
              }
            }
          }
        }
        Exported(store=dump.stringify())
      }
    }
  })
}

///|
async fn with_store(
  db : String,
  body : async (@db.Store) -> @core.Answer raise @db.StoreError,
) -> @core.Answer {
  try {
    let store = @db.open(db, migrations=@core.migrations)
    defer store.close()
    body(store)
  } catch {
    error => refused(error, db)
  }
}

///|
/// The answer refusing for `error`, the store at `db`.
fn refused(error : @db.StoreError, db : String) -> @core.Answer {
  match error {
    @db.Newer(version~, known~) =>
      @core.Answer::refuse(
        StoreNewer,
        "the store `\{db}` is at version \{version}; this `\{@core.binary}` knows up to \{known}",
        "upgrade `\{@core.binary}`: an older one never writes it",
      )
    @db.Expired(since~) =>
      @core.Answer::refuse(
        CursorExpired,
        "the changes after the cursor `\{since}` are no longer kept",
        "read the store whole again, then follow on from the cursor it answers",
      )
    @db.NotACursor(since) =>
      @core.Answer::usage(
        "`\{since}` is not a cursor `\{@core.binary}` handed out",
      )
    @db.Failed(why) =>
      @core.Answer::refuse(
        BadStore,
        "the store `\{db}` cannot be opened, read or written: \{why}",
        "check its directory is writable, or point `--db` at another file",
      )
  }
}
