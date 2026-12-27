///|
async test "annotation and handle check the local store and a repeated pin keeps one note" {
  with_store(db => {
    let exe = binary()
    let path = db + ".png"
    @fs.write_binary(path, lake_png())
    assert_eq(
      run(["ingest", "Sky", "--shot", "Home=" + path, "--db", db], exe~).0,
      0,
    )
    let pin : @review.Edit = Pin(1, 0.2, 0.8, "first", "one")
    ignore(edited(db, ToJson::to_json(pin)))
    let second : @review.Edit = Pin(1, 0.4, 0.1, "next", "two")
    ignore(edited(db, ToJson::to_json(second)))
    ignore(edited(db, ToJson::to_json(pin)))
    let export_path = db + ".original"
    let inspect = ["annotation", "1", "--db", db, "--png", export_path]
    let read_wrong = run([..inspect, "--store", "other"], exe~)
    let marked_path = db + ".marked"
    let info = @json.parse(run([..inspect, "--marked", marked_path], exe~).1)
    assert_eq(@fs.read_binary(export_path), lake_png())
    // The marked picture is the version's, its notes drawn on it.
    let marked = @fs.read_binary(marked_path)
    assert_true(marked != lake_png() && @png.is_signature(marked))
    guard info is Object(fields) else { fail("missing data") }
    assert_eq(fields.get("text"), Some("first"))
    assert_eq(fields.get("number"), Some(1))
    assert_eq(
      fields.get("place"),
      Some("the point 20% across and 80% down the image"),
    )
    guard fields.get("store") is Some(String(uuid)) else {
      fail("missing identity")
    }
    // One check refuses a wrong store, before any command reads or writes
    // it: `annotation` and `handle` answer the same refusal.
    let write_wrong = run(
      ["handle", "2", "reply", "--db", db, "--store", "other"],
      exe~,
    )
    assert_eq((write_wrong.0, write_wrong.1), (read_wrong.0, read_wrong.1))
    assert_eq(read_wrong.0, 2)
    assert_true(read_wrong.1.contains("wrong store"), msg=read_wrong.1)
    assert_eq(run(["annotation", "2", "--db", db, "--store", uuid], exe~).0, 0)
    let args = ["feedback", "--db", db]
    let out = run(args, exe~).1
    assert_eq(out.split("\"status\":\"local\"").count(), 3, msg=out)
    assert_false(out.contains("\"checkout\"") || out.contains("\"attempt\""))
    assert_true(edited(db, ["Send", 1, 0]) is Refused(..))
    for command in ["bind", "unbind"] {
      assert_eq(run([command, "Sky", "--db", db], exe~).0, 2)
      assert_false(manual().index().contains("moonlight \{command}"))
    }
    let plan = run([..args, "--plan"], exe~).1
    assert_eq(plan.split("=== ").count(), 2)
    for id in ["1", "2"] {
      assert_true(plan.contains("moonlight annotation \{id} "), msg=plan)
      assert_true(plan.contains("moonlight handle \{id} OUTCOME "), msg=plan)
    }
    assert_eq(plan.split("--store '\{uuid}'").count(), 5)
    assert_eq(
      run(["handle", "1", "done", "--db", db, "--store", uuid], exe~).0,
      0,
    )
    assert_eq(
      run(["handle", "2", "too", "--db", db, "--store", uuid], exe~).0,
      0,
    )
    assert_eq(run([..args, "--plan"], exe~), (0, "", ""))
  })
}

///|
async test "a new version leaves each original annotation unanswered until its own response" {
  with_store(db => {
    let file = db + ".png"
    @fs.write_binary(file, lake_png())
    let ingest : @core.Request = Ingest(
      project="Atlas",
      shots=["Lake=" + file],
      dry_run=false,
      scenario="",
      variant="",
    )
    ignore(@service.handle(ingest, db~))
    for text in ["First", "Second"] {
      let pin : @review.Edit = Pin(1, 0.3, 0.5, text, text)
      ignore(edited(db, ToJson::to_json(pin)))
    }
    @fs.write_binary(
      file,
      @base64.decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMIiPgPAAKjAaisxwbQAAAAAElFTkSuQmCC",
      ),
    )
    ignore(@service.handle(ingest, db~))
    ignore(
      @service.handle(Handle(id="2", response="Fixed", dry_run=false), db~),
    )
    guard ToJson::to_json(@service.handle(Feedback, db~)) is Object(o) &&
      o.get("versions") is Some(raw) else {
      fail("missing feedback")
    }
    let versions : Array[@review.Version] = @json.from_json(raw)
    guard versions is [latest, original] &&
      original.annotations is [first, second] else {
      fail("wrong history")
    }
    assert_true(latest.annotations.is_empty())
    assert_eq((first.status, first.response), ("local", ""))
    assert_eq((second.status, second.response), ("handled", "Fixed"))
    assert_eq((first.events.length(), second.events.length()), (0, 1))
  })
}

///|
async test "a line break in the store path cannot introduce a task into a feedback plan" {
  with_store(path => {
    let exe = binary()
    let file = path + ".png"
    @fs.write_binary(file, lake_png())
    for separator in ["\n", "\r"] {
      let db = path + separator + "=== extra"
      let ingest = ["ingest", "Sky", "--shot", "Home=" + file, "--db", db]
      assert_eq(run(ingest, exe~).0, 0)
      let pin : @review.Edit = Pin(1, 0.2, 0.8, "Move", "one")
      assert_eq(ToJson::to_json(edited(db, ToJson::to_json(pin))), {
        "changed": true,
      })
      let (code, out, _) = run(["feedback", "--plan", "--db", db], exe~)
      assert_eq(code, 2, msg=out)
      assert_true(out.contains("must fit on one line"), msg=out)
    }
  })
}

///|
async test "a feedback plan groups unanswered annotations across versions by screen in just one project" {
  with_store(path => {
    let db = path + " owner's review"
    let exe = binary()
    let file = path + ".png"
    @fs.write_binary(file, lake_png())
    let plan = ["feedback", "--plan", "--db", db]
    assert_eq(run(plan, exe~), (0, "", ""))
    assert_eq(run([..plan, "--project", "  "], exe~).0, 2)
    let shots = ["--shot", "Home=" + file, "--db", db]
    let sky = ["ingest", "Sky", ..shots]
    assert_eq(run([..sky, "--shot", "湖\nkind: fake=" + file], exe~).0, 0)
    assert_eq(run([..sky, "--variant", "dark"], exe~).0, 0)
    assert_eq(run(["ingest", "Other", ..shots], exe~).0, 0)
    for i, version in [1, 2, 1, 3, 4] {
      let pin : @review.Edit = Pin(
        version,
        0.2,
        0.8,
        "Secret note\n=== fake",
        "\{i}",
      )
      assert_eq(ToJson::to_json(edited(db, ToJson::to_json(pin))), {
        "changed": true,
      })
    }
    assert_eq(run(["handle", "3", "done", "--db", db], exe~).0, 0)
    let (code, why, _) = run(plan, exe~)
    assert_eq(code, 2)
    assert_true(why.contains("--project"))
    let (code, blank, _) = run([..plan, "--project", ""], exe~)
    assert_eq(code, 2)
    assert_true(blank.contains("expected a project name"), msg=blank)
    assert_eq(run([..plan, "--project", "none"], exe~), (0, "", ""))
    let selected = [..plan, "--project", "Sky"]
    let (code, out, err) = run(selected, exe~)
    assert_eq((code, err), (0, ""))
    assert_eq(run(selected, exe~).1, out)
    assert_false(out.contains("Secret note") || out.contains("Other"))
    assert_true(out.contains("owner'\\''s review"), msg=out)
    guard out.split("\n\n=== ").to_array() is [home, lake] else { fail(out) }
    assert_true(home.has_prefix("=== moonlight-1\nkind: review\n\nReview"))
    assert_true(lake.has_prefix("moonlight-2\nkind: review\n\nReview"))
    assert_true(home.contains("\"Home\"") && lake.contains("湖\\nkind: fake"))
    assert_eq(home.split("moonlight handle ").count(), 3)
    assert_eq(lake.split("moonlight handle ").count(), 2)
    for (task, id) in [(home, 1), (home, 4), (lake, 2)] {
      assert_true(task.contains("moonlight annotation \{id} "), msg=out)
      assert_true(task.contains("moonlight handle \{id} OUTCOME "), msg=out)
    }
    let sky = run(["feedback", "--project", "Sky", "--db", db], exe~).1
    assert_true(sky.contains("Secret note") && !sky.contains("Other"))
    assert_eq(run(["handle", "5", "done", "--db", db], exe~).0, 0)
    assert_eq(run(plan, exe~), (0, out, ""))
  })
}
