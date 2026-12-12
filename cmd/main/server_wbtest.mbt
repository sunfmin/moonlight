///|
async test "loopback serves the library but rejects cross-site requests" {
  with_store(db => {
    let mut statuses = (0, 0)
    serve(db, { "/index.html": b"Moonlight" }, app => {
      let listener = @moonback.listen(host="127.0.0.1", port=0)
      @async.with_task_group(group => {
        group.spawn_bg(no_wait=true, () => app.serve(listener))
        let url = "http://\{listener.local_addr()}/library"
        let (allowed, _) = @http.get(url)
        let (blocked, _) = @http.get(url, headers={
          "Sec-Fetch-Site": "cross-site",
        })
        statuses = (allowed.code, blocked.code)
      })
    })
    assert_eq(statuses, (200, 403))
  })
}

///|
/// The native suite also exercises the JS-only client in Node, without Chrome.
async test "browser views render under the JavaScript target" {
  let result = @process.run(
    "moon",
    ["test", "--target", "js", "cmd/browser"],
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  assert_eq(
    result.exit_code,
    0,
    msg=result.stdout_text() + result.stderr_text(),
  )
}
