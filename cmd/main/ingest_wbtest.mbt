///|
async test "ingest validates the whole batch and keeps distinct revisions across retries" {
  with_store(db => {
    let exe = binary()
    let path = db + ".png"
    let args = ["ingest", "Sky", "--db", db, "--shot", "Home=" + path]
    @fs.write_binary(
      path,
      @base64.decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgiPgPAAGzAVj4UtvuAAAAAElFTkSuQmCC",
      ),
    )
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
