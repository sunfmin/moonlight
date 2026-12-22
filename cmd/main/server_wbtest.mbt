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
        let page = "http://\{listener.local_addr()}/index.html".replace(
          old="127.0.0.1",
          new="localhost",
        )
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
async test "a page asked for on 127.0.0.1 is redirected to the same one on localhost, and no call of an agent is" {
  with_store(db => {
    serve(db, { "/index.html": b"Moonlight" }, app => {
      let listener = @moonback.listen(host="127.0.0.1", port=0)
      @async.with_task_group(group => {
        group.spawn_bg(no_wait=true, () => app.serve(listener))
        let at = "http://\{listener.local_addr()}"
        let there = at.replace(old="127.0.0.1", new="localhost")
        let opens : Map[@http.CaseInsensitiveString, String] = {
          "Sec-Fetch-Mode": "navigate",
          "Sec-Fetch-Dest": "document",
        }
        for asked in [("/", Map([])), ("/library?project=A", opens)] {
          let (path, headers) = asked
          let (moved, _) = @http.get(at + path, headers~)
          assert_eq(moved.code, 302, msg=path)
          assert_eq(moved.headers.get("location"), Some(there + path))
          assert_eq(@http.get(there + path, headers~).0.code, 200, msg=path)
        }
        assert_eq(@http.get(at + "/library").0.code, 200)
        // Answered there: no provider is connected.
        let (opened, _) = @http.request_text(Post, at + "/live", "{}", headers={
          "X-Moonlight": "live",
        })
        assert_eq(opened.code, 409)
      })
    })
  })
}

///|
async test "a read the studio polls costs a 304 and no body until what it answers changes" {
  with_store(db => {
    serve(db, { "/index.html": b"Moonlight" }, app => {
      let listener = @moonback.listen(host="127.0.0.1", port=0)
      @async.with_task_group(group => {
        group.spawn_bg(no_wait=true, () => app.serve(listener))
        let mut library = ("", "")
        for path in ["/library", "/library?project=Atlas", "/owner", "/flows"] {
          let url = "http://\{listener.local_addr()}\{path}"
          let (full, body) = @http.get(url)
          assert_eq(full.code, 200)
          assert_false(body.text() == "")
          let tag = full.headers.get("etag").unwrap_or("")
          assert_false(tag == "", msg=path)
          assert_true(
            full.headers.get("cache-control") == Some("private, no-cache"),
            msg=path,
          )
          let (same, none) = @http.get(url, headers={ "If-None-Match": tag })
          assert_eq((same.code, none.text()), (304, ""), msg=path)
          if path == "/library" {
            library = (url, tag)
          }
        }
        // A delivery's progress records no change, so no cursor moves: the
        // answer's own hash does.
        let store = @db.open(db, migrations=@core.migrations)
        store.write(dry_run=false, tx => {
          tx.execute("INSERT INTO submissions(id,project) VALUES(1,'Atlas')", [])
          tx.execute(
            "INSERT INTO versions(submission,screen,revision,digest) VALUES(1,'Lake',1,'d')",
            [],
          )
        })
        |> ignore
        store.close()
        let (url, tag) = library
        let (changed, body) = @http.get(url, headers={ "If-None-Match": tag })
        assert_eq(changed.code, 200)
        assert_true(body.text().contains("Lake"))
      })
    })
  })
}

///|
async test "an edit is posted only by the studio's own page, and a declined one says why with a 400" {
  with_store(db => {
    serve(db, { "/index.html": b"Moonlight" }, app => {
      let listener = @moonback.listen(host="127.0.0.1", port=0)
      @async.with_task_group(group => {
        group.spawn_bg(no_wait=true, () => app.serve(listener))
        let url = "http://\{listener.local_addr()}/review"
        // No edit is ever of version 0: refused as an edit, once it is read.
        let edit = "[\"Pin\",0,0.5,0.5,\"Lift\",\"t1\"]"
        let asked = (body : String, headers) => {
          let (response, answer) = @http.request_text(Post, url, body, headers~)
          (response.code, answer.text())
        }
        assert_eq(asked(edit, {}), (403, ""))
        let studio : Map[@http.CaseInsensitiveString, String] = {
          "X-Moonlight": "review",
        }
        assert_eq(asked("not JSON", studio), (400, ""))
        let (code, why) = asked(edit, studio)
        assert_eq(code, 400)
        assert_true(
          why.contains("invalid version, point or annotation"),
          msg=why,
        )
      })
    })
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

///|
test "a server's store refusal that cannot open its store names neither the store's path nor SQLite's reason" {
  let fault : @core.Fault = {
    code: BadStore,
    message: "cannot open the store `/secret/moonlight.db`: disk I/O error",
    fix: "check the file",
  }
  let said = served(fault)
  assert_eq(said.code, BadStore)
  assert_false(said.message.contains("/secret/moonlight.db"), msg=said.message)
  assert_false(said.message.contains("disk I/O error"), msg=said.message)
  assert_true(
    said.message.contains("cannot open, read or write its store"),
    msg=said.message,
  )
}

///|
async test "the store watch says a newer store's refusal at the read after its migration" {
  with_store(db => {
    let lines = []
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        watch_store(db, line => lines.push(line), interval=10)
      })
      @async.sleep(30)
      // A sound store is never said.
      assert_eq(lines, [])
      @db.open(db, migrations=[..@core.migrations, "SELECT 1"]).close()
      for _ in 0..<100 {
        guard lines.is_empty() else { break }
        @async.sleep(10)
      }
    })
    assert_eq(lines.length(), 1, msg=lines.join("\n"))
    assert_true(lines[0].contains("restart `moonlight serve`"), msg=lines[0])
  })
}
