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
    ignore(@service.review(db, ToJson::to_json(pin)))
    let bind = run(["bind", "Sky", "atlas", "--db", db], exe~)
    assert_eq(bind.0, 0, msg=bind.1)
    let second : @review.Edit = Pin(1, 0.4, 0.1, "next", "two")
    ignore(@service.review(db, ToJson::to_json(second)))
    ignore(@service.review(db, ToJson::to_json(pin)))
    let export_path = db + ".original"
    let inspect = ["annotation", "1", "--db", db, "--png", export_path]
    assert_true(run([..inspect, "--store", "other"], exe~).0 != 0)
    let info = @json.parse(run(inspect, exe~).1)
    assert_eq(@fs.read_binary(export_path), lake_png())
    guard info is Object(fields) else { fail("missing data") }
    assert_eq(fields.get("text"), Some("first"))
    guard fields.get("store") is Some(String(uuid)) else {
      fail("missing identity")
    }
    assert_true(
      run(["handle", "2", "reply", "--db", db, "--store", "other"], exe~).0 != 0,
    )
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
    assert_eq(ToJson::to_json(@service.review(db, send)), {
      "changed": true,
      "annotation": 1,
    })
    assert_eq(ToJson::to_json(@service.review(db, send)), { "changed": false })
    assert_false(run(args, exe~).1.contains("\"status\":\"local\""))
  })
}
