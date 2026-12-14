///|
async test "loopback serves the library but rejects cross-site requests" {
  with_store(db => {
    let mut statuses = (0, 0)
    let mut others = (0, 0, 0)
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
        // A link from another site may open the page itself, never read or
        // write through it, nor post from another origin.
        let page = "http://\{listener.local_addr()}/index.html"
        let (opened, _) = @http.get(page, headers={
          "Sec-Fetch-Site": "cross-site",
          "Sec-Fetch-Mode": "navigate",
          "Sec-Fetch-Dest": "document",
        })
        let (read, _) = @http.get(url, headers={
          "Sec-Fetch-Site": "cross-site",
          "Sec-Fetch-Mode": "navigate",
          "Sec-Fetch-Dest": "iframe",
        })
        let (posted, _) = @http.request_text(
          Post,
          "http://\{listener.local_addr()}/verdict",
          "{}",
          headers={ "X-Moonlight": "owner", "Origin": "http://evil.test" },
        )
        others = (opened.code, read.code, posted.code)
      })
    })
    assert_eq(statuses, (200, 403))
    assert_eq(others, (200, 403, 403))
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

///|
async test "serve on a store that still keeps images in SQLite says so and does not start" {
  with_store(db => {
    let store = @db.open(db, migrations=@core.migrations[:8].to_owned())
    store.write(dry_run=false, tx => {
      tx.execute("INSERT INTO images VALUES('d',x'00')", [])
    })
    |> ignore
    store.close()
    let (code, out, _) = run(["serve", "--db", db, "--port", "0"])
    assert_eq(code, 8, msg=out)
    assert_true(out.contains("\"code\":\"store_has_images\""), msg=out)
  })
}

///|
async test "a server older than its store answers /library a JSON refusal naming the restart, never the store's path" {
  with_store(db => {
    let mut answer = (0, "")
    serve(db, { "/index.html": b"Moonlight" }, app => {
      let listener = @moonback.listen(host="127.0.0.1", port=0)
      @async.with_task_group(group => {
        group.spawn_bg(no_wait=true, () => app.serve(listener))
        let url = "http://\{listener.local_addr()}/library"
        assert_eq(@http.get(url).0.code, 200)
        // A newer moonlight migrates the store while this server runs.
        @db.open(db, migrations=[..@core.migrations, "SELECT 1"]).close()
        let (response, body) = @http.get(url)
        answer = (response.code, body.text())
      })
    })
    let (code, body) = answer
    assert_eq(code, 503)
    let refusal : @core.Answer = @json.from_json(@json.parse(body))
    guard refusal is Refused(faults~, ..) else { fail(body) }
    assert_eq(faults[0].code, StoreNewer)
    let known = @core.migrations.length()
    assert_true(
      faults[0].message.contains(
        "this server is moonlight \{version}; the store is at version \{known + 1}",
      ),
      msg=body,
    )
    assert_true(faults[0].fix.contains("restart `moonlight serve`"), msg=body)
    assert_false(body.contains(db), msg=body)
  })
}

///|
test "a server says a store refusal on its terminal once, until the store answers again" {
  let said = Ref("")
  let refusal = @core.Answer::refuse(
    StoreNewer,
    "the store is newer",
    "upgrade",
  )
  let line = say(said, refusal).unwrap_or("")
  assert_true(
    line.has_prefix(
      "moonlight serve: the store is newer: restart `moonlight serve`",
    ),
    msg=line,
  )
  assert_eq(say(said, refusal), None)
  assert_eq(
    say(said, Receipt(body="{}")),
    Some("moonlight serve: the store answers again"),
  )
  assert_eq(say(said, Receipt(body="{}")), None)
}
