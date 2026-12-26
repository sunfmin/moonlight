///|
/// `body` on the path of a store another connection made, still in SQLite's
/// rollback journal, and that connection.
async fn with_unopened(
  body : async (String, @sqlite.SqliteDriver) -> Unit,
) -> Unit {
  @scratch.with_dir("db", async fn(root) {
    let path = "\{root}/notes.db"
    let other = @sqlite.SqliteDriver::open(path)
    defer other.close()
    body(path, other)
  })
}

///|
async test "opening a store another process holds waits for its lock" {
  with_unopened((path, other) => {
    other.exec_script("BEGIN IMMEDIATE")
    @async.with_task_group(group => {
      group.spawn_bg(() => {
        // `open` makes its directory, then tries the lock: these go the way of
        // that one call, so it has tried however slow the host.
        for _ in 0..<50 {
          ignore(@fs.exists(path))
        }
        other.exec_script("COMMIT")
      })
      @db.open(path, migrations=@store.notes).close()
    })
  })
}

///|
async test "a newer store not in WAL is refused and its file left as it was" {
  with_unopened((path, other) => {
    other.exec_script("PRAGMA user_version = 99")
    let before = @fs.read_binary(path)
    try @db.open(path, migrations=@store.notes) catch {
      @db.Newer(version~, ..) => assert_eq(version, 99)
      _ => fail("not refused as newer")
    } noraise {
      store => {
        store.close()
        fail("a newer store was opened")
      }
    }
    assert_true(@fs.read_binary(path) == before)
  })
}
