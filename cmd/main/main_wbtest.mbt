///|
/// The binary's path, once a test of this process has built it.
let built_binary : Ref[String?] = Ref(None)

///|
/// The binary built for native, once for all the tests: the path of its
/// executable.
async fn binary() -> String {
  if built_binary.val is Some(path) {
    return path
  }
  let built = @process.run(
    "moon",
    ["build", "--target", "native", "cmd/main"],
    stdout=Collect,
    stderr=Collect,
  )
  let path = built
    .stdout_text()
    .split("\n")
    .filter_map(line => {
      let line = line.trim()
      if line.has_suffix("main.exe") {
        line.split(" ").to_array().last().map(path => path.to_owned())
      } else {
        None
      }
    })
  guard path.next() is Some(path) else {
    fail("`moon build` named no main.exe: \{built.stdout_text()}")
  }
  built_binary.val = Some(path)
  path
}

///|
/// What the real binary answers `args`: its exit code, stdout and stderr.
/// `exe` is the binary already built, when a test has it.
async fn run(args : Array[String], exe? : String) -> (Int32, String, String) {
  let exe = match exe {
    Some(exe) => exe
    None => binary()
  }
  let ran = @process.run(
    exe,
    args,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  (ran.exit_code, ran.stdout_text(), ran.stderr_text())
}

///|
async test "doctor answers its findings, exit 0" {
  @scratch.with_dir("db", root => {
    // The store's directory is made.
    let (code, out, err) = run(["doctor", "--db", "\{root}/data/moonlight.db"])
    assert_eq((code, err), (0, ""))
    assert_eq(@json.parse(out), { "findings": [] })
  })
}

///|
async test "--version names the binary and its stamped version" {
  let (code, out, err) = run(["--version"])
  assert_eq((code, err), (0, ""))
  assert_true(out.has_prefix("\{@core.binary} 0.1.0"), msg=out)
}

///|
async test "--help and help answer the manual's index, help a topic, and one there is not is refused" {
  let (code, out, err) = run(["--help"])
  assert_eq((code, err), (0, ""))
  assert_eq(out, manual().index())
  assert_eq(run(["help"]), (0, manual().index(), ""))
  assert_eq(run(["help", "studio"]), (0, manual().topic_help("studio"), ""))
  let (code, out, _) = run(["help", "nosuch"])
  assert_eq(code, 2)
  assert_true(out.contains("no topic `nosuch`"), msg=out)
}

///|
async test "a command there is not is refused: usage, exit 2" {
  let (code, out, err) = run(["nosuch"])
  assert_eq((code, err), (2, ""))
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  guard answer is Refused(faults~, ..) && faults.length() == 1 else {
    fail("not one fault: \{out}")
  }
  assert_eq(faults[0].code, Usage)
  assert_eq(
    faults[0].fix,
    "run `\{@core.binary} --help`, then the command with what it takes",
  )
}

///|
test "the manual is whole" {
  @help.check(manual())
}

///|
/// A directory of its own for one test, which `body` uses and the test then
/// removes, given the path of a store in it.
async fn with_store(body : async (String) -> Unit) -> Unit {
  @scratch.with_dir("db", root => body("\{root}/moonlight.db"))
}

///|
/// A write of the thing `id` to the store at `db`, recording its change.
async fn changed(db : String, id : String) -> Unit {
  let store = @db.open(db, migrations=@core.migrations)
  defer store.close()
  store.write(dry_run=false, tx => {
    tx.change(kind="thing", id~, from=None, to=Some(Json::string(id)))
  })
  |> ignore
}

///|
async test "changes --since a cursor answers each change after it once, and db export the store" {
  with_store(db => {
    changed(db, "a")
    let (code, out, err) = run(["changes", "--db", db])
    assert_eq((code, err), (0, ""))
    let answer : @core.Answer = @json.from_json(@json.parse(out))
    guard answer is Changes(changes~, cursor~) && changes.length() == 1 else {
      fail(out)
    }
    changed(db, "b")
    let (_, out, _) = run(["changes", "--db", db, "--since", cursor])
    let after : @core.Answer = @json.from_json(@json.parse(out))
    guard after is Changes(changes~, ..) &&
      changes.length() == 1 &&
      changes[0].contains("\"id\":\"b\"") else {
      fail(out)
    }
    let (code, out, _) = run(["db", "export", "--db", db])
    assert_eq(code, 0)
    assert_true(out.contains("\"tables\":{"), msg=out)
  })
}

///|
async test "a store at a newer version is refused store_newer, exit 4, and not written" {
  with_store(db => {
    @db.open(db, migrations=[..@core.migrations, "SELECT 1"]).close()
    let before = @fs.read_binary(db)
    let (code, out, _) = run(["changes", "--db", db])
    assert_eq(code, 4)
    let answer : @core.Answer = @json.from_json(@json.parse(out))
    guard answer is Refused(faults~, ..) else { fail(out) }
    assert_eq(faults[0].code, StoreNewer)
    assert_eq(@fs.read_binary(db), before)
  })
}

///|
async test "a --since older than the retention is refused cursor_expired, exit 5" {
  with_store(db => {
    changed(db, "a")
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute(
        "UPDATE store_config SET value = 0 WHERE key = 'retention_seconds'",
        [],
      )
    })
    |> ignore
    store.close()
    // This write prunes the change before it.
    changed(db, "b")
    let (code, out, _) = run(["changes", "--db", db, "--since", "0"])
    assert_eq(code, 5)
    assert_true(out.contains("\"code\":\"cursor_expired\""), msg=out)
  })
}

///|
async test "a store that cannot be opened is refused bad_store; a cursor not handed out, usage" {
  let (code, out, _) = run(["doctor", "--db", "/dev/null/moonlight.db"])
  assert_eq(code, 3)
  assert_true(out.contains("\"code\":\"bad_store\""), msg=out)
  with_store(db => {
    assert_eq(run(["changes", "--db", db, "--since", "x"]).0, 2)
    assert_eq(run(["db", "nosuch", "--db", db]).0, 2)
  })
}

///|
test "image takes each mark given as --box or --point, before its value or joined to it by =, in order" {
  assert_eq(
    marks([
      "image", "--version", "3", "--box", "0.1,0.2,0.3,0.4", "--point=0.5,0.5", "--box=0.1,0.1,0.2,0.2",
    ]),
    ["0.1,0.2,0.3,0.4", "0.5,0.5", "0.1,0.1,0.2,0.2"],
  )
}
