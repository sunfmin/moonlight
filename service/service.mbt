///|
/// Answers every command, from argv and from HTTP: the one function the
/// binary carries a `Request` to. It opens the store at `db` on this
/// machine, migrating it, refuses when `expected` names another store's
/// identity, answers the request from it, and holds nothing after. Every
/// refusal is mapped here, once (`refused`). A read answers in one
/// transaction (`store.read`), a write in one `BEGIN IMMEDIATE` transaction
/// that records each change (`store.write`).
pub async fn handle(
  request : @core.Request,
  db~ : String,
  expected~ : String = "",
  repo~ : String = "",
) -> @core.Answer {
  opened(db, store => {
    if expected != "" && store.read(identity) != expected {
      return @core.Answer::usage("wrong store")
    }
    answer(store, request, db, repo)
  }) catch {
    error => refused(error, db)
  }
}

///|
/// The answer to `request`, from `store` at `db`: a refusal of the request
/// itself raised as `Declined`, the store's as its `StoreError`.
async fn answer(
  store : @db.Store,
  request : @core.Request,
  db : String,
  repo : String,
) -> @core.Answer {
  match request {
    Ingest(project~, shots~, dry_run~, scenario~, variant~) =>
      ingest(store, db, project, shots, dry_run, repo, scenario~, variant~)
    Feedback => Receipt(body=library(store).stringify())
    Library(project~, version~) =>
      Receipt(
        body=library(store, scope=scope(store, project, version)).stringify(),
      )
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
        // Host-only paths: a source's root and origin, an agent's session.
        for table in ["sources", "deliveries", "entries"] {
          if tables.get(table) is Some(Array(rows)) {
            for row in rows {
              if row is Object(fields) {
                fields.remove("root")
                fields.remove("origin")
                fields.remove("session")
              }
            }
          }
        }
      }
      Exported(store=dump.stringify())
    }
    Bind(project~, checkout~) => bind(store, db, project, checkout)
    Annotation(id~, png~, marked~) => annotation(store, db, id, png, marked)
    Verdicts => verdicts(store)
    RequestReview(version~, project~, flow~, note~) =>
      request_review(store, version, project, flow, note)
    Withdraw(request~, reason~) => withdraw(store, request, reason)
    Retire(versions~, reason~) => retire(store, versions, reason)
    Review(edit~) => review(store, db, body(edit))
    Flows => Receipt(body=flows(store).stringify())
    Owner => Receipt(body=owner_state(store).stringify())
    Enroll(registration~) => enroll(store, body(registration))
    Propose(proposal~) => propose(store, db, body(proposal))
    Decide(verdict~) => decide(store, body(verdict))
    Pending => {
      let answer : Json = { "pending": Json::array(pending(store)) }
      Receipt(body=answer.stringify())
    }
    Pend(choice~) => pend(store, db, body(choice))
    Unpend(id~) => unpend(store, id)
    Image(digest~, thumbnail~) => image(store, db, digest, thumbnail~)
    SignInChallenge(nonce~) => sign_in_challenge(store, nonce)
    SignIn(nonce~, assertion~) => sign_in(store, nonce, body(assertion))
    Capture(project~, screen~, png~, state~, digest~, latest~) =>
      capture(
        store,
        db,
        project,
        screen,
        png,
        body(state),
        digest~,
        latest=body(latest),
      )
    Annotate(frame~, notes~) => annotate(store, db, frame, body(notes))
    Context(frame~, marks~, session~) =>
      context(store, db, frame, body(marks), body(session))
    Picture(version~, out~, marks~) => picture(store, db, version, out, marks)
    Discussion(id~) => discussion(store, id)
    Discuss(id~, kind~, text~, agent~, session~, commit~, after~, proposal~) =>
      discuss(store, id, kind, text, agent, session, commit, after, proposal)
    Forward(id~, text~) => forward(store, db, id, text)
  }
}

///|
/// A request's JSON field, as JSON: `null` when it is not JSON, for the
/// command to refuse as it refuses any other invalid body.
fn body(text : String) -> Json {
  @json.parse(text) catch {
    _ => Json::null()
  }
}

///|
/// Opens the store at `db`, migrated, for `body`, and closes it after: the
/// one place the store is opened, for `handle` and for the background tasks.
async fn[T] opened(db : String, body : async (@db.Store) -> T) -> T {
  let store = @db.open(db, migrations=@core.migrations)
  defer store.close()
  body(store)
}

///|
/// The answer refusing for `error`, the store at `db`: a `Declined` request
/// as a usage refusal, its reason for whoever asked; a store's error as
/// itself; anything else as the store's failure.
fn refused(error : Error, db : String) -> @core.Answer {
  match error {
    Declined(why) => @core.Answer::usage(why)
    Unverified(why) =>
      @core.Answer::refuse(
        BadImage,
        why,
        "restore the file from a backup, or ingest the shot again; it is never served as it is",
      )
    @db.Failed(why) if why.contains(
        @help.Table::code(@core.Refusal::ImagesInStore),
      ) =>
      @core.Answer::refuse(
        ImagesInStore,
        "the store keeps its images in SQLite, as moonlight before 0.1.15 did; they are not converted",
        "empty the store's images and versions (keep `owners`, `identity` and `store_config`), or point `--db` at a new store",
      )
    @db.Newer(version~, known~) =>
      @core.Answer::refuse(
        StoreNewer,
        "the store is at version \{version}; this `\{@core.binary}` knows up to \{known}",
        "upgrade `\{@core.binary}`: an older one never writes the store `\{db}`",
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
    @db.Failed(why) => store_failed(why, db)
    other => store_failed(other.to_string(), db)
  }
}

///|
fn store_failed(why : String, db : String) -> @core.Answer {
  @core.Answer::refuse(
    BadStore,
    "the store `\{db}` cannot be opened, read or written: \{why}",
    "check its directory is writable, or point `--db` at another file",
  )
}
