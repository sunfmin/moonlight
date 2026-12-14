///|
async test "recovered receipts retain their action and only track the matching issue" {
  host_programs.acquire()
  defer host_programs.release()
  @scratch.with_dir("recovery", dir => {
    let db = dir + "/store.db"
    let store = @db.open(db, migrations=@core.migrations)
    defer store.close()
    // Simulate a restart after filing one note and commenting on another issue.
    let (uuid, _) = store.write(dry_run=false, tx => {
      tx.execute("INSERT INTO images VALUES ('lake', X'00')", [])
      tx.execute("INSERT INTO submissions(id,project) VALUES (1,'Sky')", [])
      tx.execute(
        "INSERT INTO versions(id,submission,screen,revision,digest) VALUES (1,1,'Lake',1,'lake')",
        [],
      )
      tx.execute(
        "INSERT INTO annotations(id,version,x,y,body,token) VALUES (1,1,0,0,'first','a'),(2,1,0,0,'second','b')",
        [],
      )
      tx.execute(
        "INSERT INTO deliveries(annotation,checkout,target,origin) VALUES (1,'atlas',-1,'example.invalid/atlas'),(2,'atlas',8,'')",
        [],
      )
      identity(tx)
    })
    // The automatic delivery must find its original checkout on restart.
    @fs.mkdir(dir + "/.git")
    @fs.write_text(
      dir + "/git",
      "#!/bin/sh\necho https://example.invalid/atlas.git",
      permission=0o700,
    )
    // Both brief reads return #7. Its progress must never leak to #8.
    @fs.write_text(
      dir + "/factorium",
      (
        $|#!/bin/sh
        $|ticket='{"number":7,"checkout":"atlas","title":"Review [Moonlight \{uuid}/1]","status":"working","worker":"sam"}'
        $|case "$*" in
        $|  "checkout list") echo '[{"name":"atlas","path":"\{dir}","base":"main","proving":"proving"}]' ;;
        $|  "issue list atlas --closed") echo "[$ticket]" ;;
        $|  "issue show atlas 7") echo '{"body":"[Moonlight \{uuid}/1]","comments":[]}' ;;
        $|  "issue show atlas 8") echo '{"body":"","comments":[{"text":"[Moonlight \{uuid}/2]"}]}' ;;
        $|  "issue show atlas 7 --brief"|"issue show atlas 8 --brief") echo "$ticket" ;;
        $|  *) exit 1 ;;
        $|esac
      ),
      permission=0o700,
    )
    let path = @env.get_env_var("PATH").unwrap()
    // Ahead of the PATH, not in place of it: other tests of this process run
    // programs meanwhile (a scratch directory is removed by `rm`).
    @env.set_env_var("PATH", "\{dir}:\{path}")
    defer @env.set_env_var("PATH", path)
    drain(store, db)
    track(store)
    guard ToJson::to_json(handle(Feedback, db~)) is Object(o) &&
      o.get("versions") is Some(raw) else {
      fail("missing feedback")
    }
    let versions : Array[@review.Version] = @json.from_json(raw)
    guard versions[0].annotations is [first, second] else {
      fail("missing notes")
    }
    assert_eq(
      (first.issue, first.action, first.status),
      (7, "created", "in_progress"),
    )
    assert_eq(
      (second.issue, second.action, second.status),
      (8, "appended", "delivered"),
    )
  })
}
