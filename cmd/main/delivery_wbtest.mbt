///|
async test "only new bound pins queue automatically and explicit send is idempotent" {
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
    let bind = run(["bind", "Sky", "atlas", "--db", db], exe~)
    assert_eq(bind.0, 0, msg=bind.1)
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
    assert_true(
      out.contains("\"status\":\"local\"") &&
      out.contains("\"status\":\"pending\"") &&
      out.contains("\"checkout\":\"atlas\""),
      msg=out,
    )
    let send : Json = ToJson::to_json(@review.Edit::Send(1, 0))
    assert_eq(ToJson::to_json(edited(db, send)), {
      "changed": true,
      "annotation": 1,
    })
    assert_eq(ToJson::to_json(edited(db, send)), { "changed": false })
    assert_false(run(args, exe~).1.contains("\"status\":\"local\""))
  })
}

///|
async test "closing the review leaves each original annotation unanswered until its own response" {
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
    ignore(bound(db, "Atlas", Some("trail")))
    for text in ["First", "Second"] {
      let pin : @review.Edit = Pin(1, 0.3, 0.5, text, text)
      ignore(edited(db, ToJson::to_json(pin)))
    }
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE deliveries SET issue=3,progress='closed'", [])
    })
    |> ignore
    store.close()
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
    assert_eq((first.status, first.response), ("delivered", ""))
    assert_eq((second.status, second.response), ("handled", "Fixed"))
    assert_eq((first.issue, second.issue), (3, 3))
  })
}

///|
async test "invalid checkout names leave a binding intact until unbind" {
  with_store(db => {
    let exe = binary()
    let bind = ["bind", "Sky", "atlas.v2", "--db", db]
    assert_eq(@json.parse(run(bind, exe~).1), { "changed": true })
    for name in ["", "-option", "bad/name"] {
      assert_true(bound(db, "Sky", Some(name)) is Refused(..))
    }
    assert_eq(@json.parse(run(bind, exe~).1), { "changed": false })
    let unbind = ["unbind", "Sky", "--db", db]
    assert_eq(@json.parse(run(unbind, exe~).1), { "changed": true })
    guard @json.parse(run(["changes", "--db", db], exe~).1)
      is { "changes": Array(changes), .. } else {
      fail("missing binding history")
    }
    assert_true(
      changes
      .iter()
      .any(change => {
        change
        is {
          "kind": "binding",
          "id": "Sky",
          "from": "atlas.v2",
          "to": Null,
          ..
        }
      }),
    )
    assert_eq(@json.parse(run(unbind, exe~).1), { "changed": false })
  })
}
