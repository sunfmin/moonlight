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
    assert_eq(ToJson::to_json(@service.review(db, request)), { "changed": true })
    assert_eq(ToJson::to_json(@service.review(db, request)), {
      "changed": false,
    })
    let invalid : Array[@review.Edit] = [
      Pin(1, 2.0, 0.6, "move", "two"),
      Pin(1, 0.3, 0.6, " ", "three"),
      Pin(1, 0.3, 0.6, "changed", "one"),
      Approve(99, true),
    ]
    for edit in invalid {
      assert_true(@service.review(db, ToJson::to_json(edit)) is Refused(..))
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
async test "screens share one submission but keep independent approval and favourite state" {
  with_store(db => {
    let path = db + ".png"
    @fs.write_binary(path, lake_png())
    let ingest = @core.Request::Ingest(
      project="Sky",
      shots=["Lake=" + path, "Hill=" + path],
      dry_run=false,
    )
    guard @service.handle(ingest, db~) is Receipt(..) else {
      fail("ingest failed")
    }
    let edits : Array[@review.Edit] = [Approve(1, true), Favourite(2, true)]
    for edit in edits {
      assert_eq(ToJson::to_json(@service.review(db, ToJson::to_json(edit))), {
        "changed": true,
      })
    }
    guard ToJson::to_json(@service.handle(Feedback, db~)) is Object(body) &&
      body.get("versions") is Some(rows) else {
      fail("missing versions")
    }
    let versions : Array[@review.Version] = @json.from_json(rows)
    guard versions is [lake, hill] else { fail("expected two screens") }
    assert_eq((lake.screen, hill.screen), ("Lake", "Hill"))
    assert_eq(lake.submission, hill.submission)
    assert_eq((lake.approved, lake.favourite), (true, false))
    assert_eq((hill.approved, hill.favourite), (false, true))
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
        Ingest(project="Sky", shots~, dry_run=false),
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
