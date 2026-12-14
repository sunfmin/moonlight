///|
fn lake_png() -> Bytes raise {
  @base64.decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgiPgPAAGzAVj4UtvuAAAAAElFTkSuQmCC",
  )
}

///|
async test "ingest validates the whole batch and keeps distinct revisions across retries" {
  with_store(db => {
    let exe = binary()
    let path = db + ".png"
    let args = ["ingest", "Sky", "--db", db, "--shot", "Home=" + path]
    @fs.write_binary(path, lake_png())
    let (usage, message, _) = run([..args, "--repo", ""], exe~)
    assert_eq(usage, 2, msg=message)
    assert_true(message.contains("expected a repository path"), msg=message)
    let (code, out, _) = run([..args, "--shot", "Other=missing.png"], exe~)
    assert_true(code != 0 && out.contains("invalid_shot"), msg=out)
    assert_true(run([..args, "--dry-run"], exe~).1.contains("\"changed\":true"))
    let first = run(args, exe~).1
    assert_true(first.contains("\"changed\":true"), msg=first)
    assert_true(run(args, exe~).1.contains("\"changed\":false"))
    @fs.write_binary(
      path,
      @base64.decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMIiPgPAAKjAaisxwbQAAAAAElFTkSuQmCC",
      ),
    )
    let next = run(args, exe~).1
    assert_true(next.contains("\"revision\":2"), msg=next)
    @fs.remove(path)
    let history = run(["changes", "--db", db], exe~).1
    assert_true(
      history.contains("\"revision\":1") && history.contains("\"revision\":2"),
    )
  })
}

///|
async test "a pin belongs to one version and retrying its token is idempotent" {
  with_store(db => {
    let path = db + ".png"
    @fs.write_binary(path, lake_png())
    let args = ["ingest", "Atlas", "--db", db, "--shot", "Lake=" + path]
    let exe = binary()
    assert_eq(run(args, exe~).0, 0)
    @fs.remove(path)
    let edit : @review.Edit = Pin(1, 0.3, 0.6, "move", "one")
    let request = ToJson::to_json(edit)
    assert_eq(ToJson::to_json(edited(db, request)), { "changed": true })
    assert_eq(ToJson::to_json(edited(db, request)), { "changed": false })
    let invalid : Array[@review.Edit] = [
      Pin(1, 2.0, 0.6, "move", "two"),
      Pin(1, 0.3, 0.6, " ", "three"),
      Pin(1, 0.3, 0.6, "changed", "one"),
      Favourite(99, true),
    ]
    for edit in invalid {
      assert_true(edited(db, ToJson::to_json(edit)) is Refused(..))
    }
    let handle = ["handle", "1", "moved", "--db", db]
    assert_eq(@json.parse(run(handle, exe~).1), { "changed": true })
    assert_eq(@json.parse(run(handle, exe~).1), { "changed": false })
    let out = run(["feedback", "--db", db], exe~).1
    assert_true(out.contains("\"response\":\"moved\""), msg=out)
    assert_true(run(["handle", "404", "missing", "--db", db], exe~).0 != 0)
  })
}

///|
async test "screens share one submission but keep independent favourite state" {
  with_store(db => {
    let path = db + ".png"
    @fs.write_binary(path, lake_png())
    let ingest = @core.Request::Ingest(
      project="Sky",
      shots=["Lake=" + path, "Hill=" + path],
      dry_run=false,
      scenario="",
      variant="",
    )
    guard @service.handle(ingest, db~) is Receipt(..) else {
      fail("ingest failed")
    }
    let edit : @review.Edit = Favourite(2, true)
    assert_eq(ToJson::to_json(edited(db, ToJson::to_json(edit))), {
      "changed": true,
    })
    // The approve toggle of earlier releases records nothing any more: only
    // an owner's signed verdict approves (ADR 0004).
    let toggle : Json = { "Approve": [1, true] }
    assert_true(edited(db, toggle) is Refused(..))
    guard ToJson::to_json(@service.handle(Feedback, db~)) is Object(body) &&
      body.get("versions") is Some(rows) else {
      fail("missing versions")
    }
    let versions : Array[@review.Version] = @json.from_json(rows)
    guard versions is [lake, hill] else { fail("expected two screens") }
    assert_eq((lake.screen, hill.screen), ("Lake", "Hill"))
    assert_eq(lake.submission, hill.submission)
    assert_eq((lake.approved, lake.favourite), (false, false))
    assert_eq((hill.approved, hill.favourite), (false, true))
  })
}

///|
/// Each fixture directory has itself as its absolute local origin. The
/// tracker already knows coast and returns the wrong base on the first add.
async test "ingest verifies new checkouts and requires confirmation to switch origins" {
  @scratch.with_dir("sources", dir => {
    let dir = @fs.realpath(dir)
    let db = dir + "/review.db"
    for name in ["atlas", "coast"] {
      @fs.mkdir(dir + "/" + name)
      @fs.mkdir(dir + "/" + name + "/.git")
      @fs.write_binary(dir + "/" + name + "/lake.png", lake_png())
    }
    @fs.write_text(
      dir + "/git",
      (
        #|#!/bin/sh
        #|case "$3" in
        #|  rev-parse) printf '%s\n' "$2" "$2/.git" ;;
        #|  remote) echo "$2" ;;
        #|  for-each-ref) echo 'refs/heads/main ' ;;
        #|  *) exit 1 ;;
        #|esac
      ),
      permission=0o700,
    )
    @fs.write_text(
      dir + "/factorium",
      (
        $|#!/bin/sh
        $|coast='{"name":"coast","path":"\{dir}/coast","base":"main","proving":"proving"}'
        $|atlas='{"name":"atlas","path":"\{dir}/atlas","base":"master","proving":"proving"}'
        $|case "$*" in
        $|  "checkout add atlas "*) : > "\{dir}/added"; echo '{}' ;;
        $|  "checkout list")
        $|    if [ -f "\{dir}/added" ]; then echo "[$coast,$atlas]"; else echo "[$coast]"; fi ;;
        $|  *) exit 1 ;;
        $|esac
      ),
      permission=0o700,
    )
    let exe = binary()
    async fn ingest(
      name : String,
      options : Array[String],
    ) -> (String, String) {
      let result = @process.run(
        exe,
        [
          "ingest",
          "Sky",
          "--db",
          db,
          "--shot",
          "Lake=\{dir}/\{name}/lake.png",
          ..options,
        ],
        extra_env={ "PATH": dir },
        stdout=Collect,
      )
      let answer = @json.parse(result.stdout_text())
      guard answer is Object(o) &&
        o.get("checkout") is Some(String(checkout)) &&
        o.get("reason") is Some(String(reason)) else {
        fail(answer.stringify())
      }
      (checkout, reason)
    }
    let (wrong, reason) = ingest("atlas", [])
    assert_eq(wrong, "")
    assert_true(reason.contains("注册信息不符"), msg=reason)
    assert_eq(ingest("coast", ["--repo", dir + "/coast"]), ("coast", ""))
    // A shot kept outside the named repository renders that repository's
    // revision, not the one of the directory it was written to.
    @fs.mkdir(dir + "/shots")
    @fs.mkdir(dir + "/shots/.git")
    @fs.write_binary(
      dir + "/shots/lake.png",
      @base64.decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMIiPgPAAKjAaisxwbQAAAAAElFTkSuQmCC",
      ),
    )
    assert_eq(ingest("shots", ["--repo", dir + "/coast"]), ("coast", ""))
    guard @service.handle(Feedback, db~) is Receipt(body~) &&
      @json.parse(body) is Object(library) &&
      library.get("versions") is Some(rows) else {
      fail("missing library")
    }
    let versions : Array[@review.Version] = @json.from_json(rows)
    assert_true(
      versions.iter().any(v => v.source.has_prefix(dir + "/coast")) &&
      !versions.iter().any(v => v.source.contains("/shots")),
      msg=body,
    )
    let (conflict, why) = ingest("atlas", [])
    assert_eq(conflict, "")
    assert_true(why.contains("--repo"), msg=why)
  })
}

///|
async test "invalid batches refuse the offending shot without publishing earlier versions" {
  with_store(db => {
    let path = db + ".png"
    @fs.write_binary(path, lake_png())
    @fs.write_binary(db + ".bad", b"not a PNG")
    let first = "Lake=" + path
    let cases : Array[(FixedArray[String], String)] = [
      ([], "missing project or shots"),
      ([first, "Hill"], "expected Screen=file.png"),
      ([first, " Lake =" + path], "empty or repeated screen name"),
      ([first, "Hill=" + db + ".bad"], "invalid or oversized PNG for Hill"),
    ]
    for item in cases {
      let (shots, reason) = item
      let answer = @service.handle(
        Ingest(project="Sky", shots~, dry_run=false, scenario="", variant=""),
        db~,
      )
      guard answer is Refused(error~, faults~) else {
        fail("accepted invalid batch")
      }
      assert_eq((error, faults[0].code), (reason, InvalidShot))
    }
    guard @service.handle(Feedback, db~) is Receipt(body~) &&
      @json.parse(body) is Object(library) else {
      fail("missing library")
    }
    assert_eq(library.get("versions"), Some([]))
    guard @service.handle(Changes(since=None), db~) is Changes(changes~, ..) else {
      fail("missing change log")
    }
    assert_eq(changes.length(), 0)
  })
}

///|
async test "an unbound project's --repo records its root for flows and registers no checkout" {
  @scratch.with_dir("unbound", dir => {
    let dir = @fs.realpath(dir)
    let db = dir + "/review.db"
    @fs.mkdir(dir + "/fixture")
    @fs.mkdir(dir + "/fixture/.git")
    @fs.write_binary(dir + "/fixture/lake.png", lake_png())
    @fs.write_text(
      dir + "/git",
      (
        #|#!/bin/sh
        #|case "$3" in
        #|  rev-parse) printf '%s\n' "$2" "$2/.git" ;;
        #|  remote) echo "$2" ;;
        #|  for-each-ref) echo 'refs/heads/main ' ;;
        #|  *) exit 1 ;;
        #|esac
      ),
      permission=0o700,
    )
    @fs.write_text(
      dir + "/factorium",
      (
        $|#!/bin/sh
        $|case "$*" in
        $|  "checkout add"*) : > "\{dir}/added"; echo '{}' ;;
        $|  "checkout list") echo '[]' ;;
        $|  *) exit 1 ;;
        $|esac
      ),
      permission=0o700,
    )
    let exe = binary()
    async fn cli(args : Array[String]) -> String {
      @process.run(
        exe,
        [..args, "--db", db],
        extra_env={ "PATH": dir },
        stdout=Collect,
      ).stdout_text()
    }
    ignore(cli(["unbind", "Fixture"]))
    let receipt = cli([
      "ingest",
      "Fixture",
      "--shot",
      "Lake=\{dir}/fixture/lake.png",
      "--repo",
      dir + "/fixture",
    ])
    assert_true(receipt.contains("\"checkout\":\"\""), msg=receipt)
    assert_false(@fs.exists(dir + "/added"))
    let store = @db.open(db, migrations=@core.migrations)
    defer store.close()
    let rows = store.read(tx => {
      tx.query("SELECT root,mode FROM sources WHERE project='Fixture'", [])
    })
    assert_eq(rows.map(r => (r.text(0), r.text(1))), [(dir + "/fixture", "off")])
  })
}
