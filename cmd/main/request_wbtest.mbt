///|
async test "request without --version asks for the review of a project's flow, bound to its target and replayed there" {
  with_store(db => {
    let exe = binary()
    let root = db.replace(old="/moonlight.db", new="/repo")
    @fs.mkdir(root + "/qa/flows/save", recursive=true)
    let flow = root + "/qa/flows/save/flow.json"
    let unbound =
      #|{"kind": "trot-cli.flow", "version": 1, "name": "save", "title": "Save",
      #| "description": "Save", "engine": "scene", "script": null,
      #| "steps": [{"name": "Save", "description": "Saved", "screen": "editor", "state": "saved"}]
    @fs.write_text(flow, unbound + "}")
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute("INSERT INTO sources(project,root) VALUES('Sky',?)", [
        Text(root),
      ])
    })
    |> ignore
    store.close()
    let asked = ["request", "--project", "Sky", "--flow", "save", "--db", db]
    let (code, out, _) = run([..asked, "--note", "ready"], exe~)
    assert_eq(code, 2, msg=out)
    assert_true(out.contains("trot-cli explore --target"), msg=out)
    @fs.write_text(
      flow,
      unbound +
      ", \"target\": {\"platform\": \"ios\", \"deviceFamily\": \"iphone\"}}",
    )
    let (code, out, _) = run([..asked, "--note", "ready"], exe~)
    assert_eq(code, 2, msg=out)
    assert_true(out.contains("trot-cli replay"), msg=out)
    @fs.write_text(
      root + "/qa/flows/save/replay.json",
      (
        #|{"kind": "trot-cli.replay", "version": 1, "commit": "ef817f8", "verdict": "green",
        #| "findings": [], "pictures": [], "target": {"platform": "ios", "deviceFamily": "iphone"},
        #| "runtime": {"platform": "ios", "deviceFamily": "iphone", "environment": "device", "osVersion": "26.0"}}
      ),
    )
    let (code, out, err) = run([..asked, "--note", "ready"], exe~)
    assert_eq(code, 0, msg=out + err)
    let listed = run(["verdicts", "--db", db], exe~).1
    assert_true(
      listed.contains("\"flow\":\"save\"") && listed.contains("\"ready\""),
      msg=listed,
    )
  })
}

///|
/// A review edit, posted as `POST /review` posts it: through `handle`.
async fn edited(db : String, edit : Json) -> @core.Answer {
  @service.handle(Review(edit=edit.stringify()), db~)
}

///|
/// `bind`, or `unbind` with no checkout, as the binary asks it.
async fn bound(
  db : String,
  project : String,
  checkout : String?,
) -> @core.Answer {
  @service.handle(Bind(project~, checkout~), db~)
}

///|
async test "request --withdraw and retire take back what an agent asked, each with why" {
  with_store(db => {
    let exe = binary()
    let path = db + ".png"
    @fs.write_binary(path, lake_png())
    assert_eq(
      run(
        [
          "ingest",
          "Sky",
          "--shot",
          "Home=" + path,
          "--shot",
          "Settings=" + path,
          "--db",
          db,
        ],
        exe~,
      ).0,
      0,
    )
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute("INSERT INTO requests(subject,note) VALUES('{}','old')", [])
    })
    |> ignore
    store.close()
    let withdraw = ["request", "--withdraw", "1", "--db", db]
    let (code, out, _) = run([..withdraw, "--reason", "redrawn"], exe~)
    assert_eq(code, 0, msg=out)
    let listed = run(["verdicts", "--db", db], exe~).1
    assert_true(
      listed.contains("\"superseded\":\"已撤回：redrawn\""),
      msg=listed,
    )
    assert_eq(run(["request", "--withdraw", "x", "--db", db], exe~).0, 2)
    let (code, out, _) = run(
      [
        "retire", "--version", "1", "--version", "2", "--reason", "gone", "--db",
        db,
      ],
      exe~,
    )
    assert_eq(code, 0, msg=out)
    // Kept with why, one for each: the version, a PNG alone, is history
    // already.
    let kept = run(["db", "export", "--db", db], exe~).1
    assert_eq(kept.split("\"reason\":\"gone\"").count() - 1, 2, msg=kept)
  })
}
