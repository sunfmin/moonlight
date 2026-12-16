///|
/// The migrations of the tests' store: a table of notes, by id.
let notes : Array[String] = [
  "CREATE TABLE notes (id TEXT PRIMARY KEY, text TEXT NOT NULL)",
]

///|
/// A store of notes in a directory of its own, which `body` uses and the
/// test then removes, with the store's path.
async fn with_store(body : async (@db.Store, String) -> Unit) -> Unit {
  @scratch.with_dir("store", root => {
    // Its directory is made: the path is one level below the scratch one.
    let path = "\{root}/data/notes.db"
    let store = @db.open(path, migrations=notes)
    defer store.close()
    body(store, path)
  })
}

///|
/// A write of the tests' tool: the note `id` set to `text`, idempotent,
/// recording its change. Answers whether it changed the store.
fn set(
  store : @db.Store,
  id : String,
  text : String,
  dry_run~ : Bool = false,
) -> Bool raise {
  let (_, changed) = store.write(dry_run~, tx => {
    let before = tx.query("SELECT text FROM notes WHERE id = ?", [Text(id)])
    let from = before.get(0).map(row => Json::string(row.text(0)))
    tx.execute("INSERT OR REPLACE INTO notes VALUES (?, ?)", [
      Text(id),
      Text(text),
    ])
    tx.change(kind="note", id~, from~, to=Some(Json::string(text)))
  })
  changed
}

///|
/// The ids of `changes`, in order.
fn ids(changes : Array[Json]) -> Array[String] {
  changes.map(change => {
    guard change is Object(change) && change.get("id") is Some(String(id)) else {
      return "?"
    }
    id
  })
}

///|
async test "a dry run answers as the write would and writes nothing" {
  with_store((store, _) => {
    assert_true(set(store, "a", "x", dry_run=true))
    let (changes, cursor) = store.changes(None)
    assert_eq((changes, cursor), ([], "0"))
    assert_eq(store.read(tx => tx.query("SELECT * FROM notes", [])), [])
  })
}

///|
async test "a write run twice appends one change" {
  with_store((store, _) => {
    assert_true(set(store, "a", "x"))
    assert_true(!set(store, "a", "x"))
    let (changes, cursor) = store.changes(None)
    assert_eq(cursor, "1")
    assert_eq(
      Json::array(changes)
      .stringify(escape_slash=false)
      .contains("\"cursor\":\"1\","),
      true,
    )
    guard changes is [Object(change)] else { fail("not one change") }
    assert_eq(change.get("kind"), Some(Json::string("note")))
    assert_eq(change.get("from"), Some(Json::null()))
    assert_eq(change.get("to"), Some(Json::string("x")))
  })
}

///|
async test "changes --since a read's cursor misses none and repeats none" {
  with_store((store, _) => {
    ignore(set(store, "a", "1"))
    let cursor = store.read(tx => tx.cursor())
    ignore(set(store, "b", "1"))
    ignore(set(store, "a", "2"))
    let (changes, next) = store.changes(Some(cursor))
    assert_eq(ids(changes), ["b", "a"])
    assert_eq(store.changes(Some(next)), ([], next))
  })
}

///|
async test "a store at a newer user_version is refused store_newer and not written" {
  with_store((store, path) => {
    ignore(set(store, "a", "x"))
    store.close()
    let before = @fs.read_binary(path)
    let refused = try {
      @db.open(path, migrations=[]) |> ignore
      None
    } catch {
      error => Some(error)
    }
    assert_eq(refused, Some(Newer(version=1, known=0)))
    assert_eq(@fs.read_binary(path), before)
  })
}

///|
async test "a --since older than the retention is refused cursor_expired" {
  with_store((store, _) => {
    ignore(set(store, "a", "1"))
    let kept = store.read(tx => tx.cursor())
    let (_, changed) = store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE store_config SET value = 0 WHERE key = 'retention_seconds'",
        [],
      )
    })
    assert_true(!changed)
    // The next write prunes every change before it.
    ignore(set(store, "b", "1"))
    assert_eq(refusal(() => store.changes(Some("0"))), Some(Expired(since="0")))
    // The last cursor pruned still follows on, missing nothing.
    assert_eq(ids(store.changes(Some(kept)).0), ["b"])
    assert_eq(refusal(() => store.changes(Some("x1"))), Some(NotACursor("x1")))
  })
}

///|
async test "opening migrates once, on user_version, and export answers the store whole" {
  with_store((store, path) => {
    ignore(set(store, "a", "x"))
    store.close()
    // Opened again with one more step: only that step runs.
    let more = [..notes, "ALTER TABLE notes ADD COLUMN n INTEGER"]
    let store = @db.open(path, migrations=more)
    defer store.close()
    let dumped = store.dump()
    guard dumped is Object(dumped) &&
      dumped.get("tables") is Some(Object(tables)) else {
      fail("not an export")
    }
    assert_eq(dumped.get("version"), Some(Json::number(2)))
    assert_eq(
      tables.get("notes"),
      Some(Json::array([{ "id": "a", "text": "x", "n": Json::null() }])),
    )
    assert_true(tables.contains("changes"))
    assert_true(tables.contains("store_config"))
  })
}

///|
test "the store is --db's path, else in the XDG data directory" {
  assert_eq(@db.path("/a.db", name="t", env=Map([])), "/a.db")
  assert_eq(
    @db.path("", name="t", env=Map([("XDG_DATA_HOME", "/x")])),
    "/x/t/t.db",
  )
  assert_eq(
    @db.path("", name="t", env=Map([("HOME", "/h")])),
    "/h/.local/share/t/t.db",
  )
}

///|
/// What `body` was refused for; `None` when it answered.
fn[T] refusal(body : () -> T raise @db.StoreError) -> @db.StoreError? {
  try {
    body() |> ignore
    None
  } catch {
    error => Some(error)
  }
}
