///|
test "the agent serves the one port from the installed program, at load and kept alive, with the installing shell's PATH" {
  let env : Map[String, String] = {
    "HOME": "/Users/a",
    "PATH": "/b&c:/usr/bin",
    "MOONLIGHT_DB": "/tmp/other.db",
  }
  let agent = definition("/brew/opt/moonlight/bin/moonlight", env)
  for
    said in [
      "<key>RunAtLoad</key>\n  <true/>", "<key>KeepAlive</key>\n  <true/>", "<string>/brew/opt/moonlight/bin/moonlight</string>\n    <string>serve</string>\n    <string>--port</string>\n    <string>47127</string>\n    <string>--until-upgraded</string>\n",
      "<key>PATH</key>\n    <string>/b&amp;c:/usr/bin</string>", "<string>/Users/a/Library/Logs/moonlight/serve.log</string>",
    ] {
    assert_true(agent.contains(said), msg=agent)
  }
  // The default store, and the registry of providers: no flag says otherwise.
  assert_false(agent.contains("MOONLIGHT_DB"), msg=agent)
  assert_false(agent.contains("--no-discover"), msg=agent)
}

///|
test "the agent names Homebrew's opt path, which outlives an upgrade, and any other program as it is" {
  assert_eq(
    lasting("/brew/Cellar/moonlight/0.1.28/bin/moonlight"),
    "/brew/opt/moonlight/bin/moonlight",
  )
  assert_eq(lasting("/src/moonlight"), "/src/moonlight")
}

///|
async test "the process that listens on a port is named by its pid" {
  let server = @socket.TcpServer(@socket.Addr::parse("127.0.0.1:0"))
  defer server.close()
  let port = @string.parse_int(
    server.local_addr().to_string().split(":").last().unwrap(),
  )
  guard holders(port) is [holder] else { fail("not one holder of \{port}") }
  let found = holder.found(port)
  assert_true(holder.pid > 1 && found.finding.contains("process \{holder.pid}"))
  assert_true(found.fix.contains("-p \{holder.pid}"))
}

///|
test "the service's process is the pid launchd prints, none when it prints none" {
  let printed = (lines : String) => {
    "gui/501/com.github.sunfmin.moonlight = {\n\tactive count = 1\n\{lines}\tlast exit code = 0\n}\n"
  }
  assert_eq(pid_in(printed("\tstate = running\n\n\tpid = 4242\n")), Some(4242))
  assert_eq(pid_in(printed("\tstate = not running\n")), None)
}

///|
test "another process on the port is found whether or not the service is installed, the service's own never" {
  let judge = (installed, pid, holders) => {
    judged(installed~, pid~, holders~, log="/log").map(f => {
      "\{f.finding}. \{f.fix}"
    })
  }
  let other : Holder = { pid: 42, command: "node", }
  let own : Holder = { pid: 7, command: "moonlight", }
  for case in [(false, None), (true, None), (true, Some(7))] {
    let (installed, pid) = case
    guard judge(installed, pid, [other]) is [said] else {
      fail("one finding for \{installed}")
    }
    assert_true(said.contains("process 42 (node)"), msg=said)
    assert_true(said.contains("no other port"), msg=said)
    assert_eq(said.contains("service install"), !installed, msg=said)
  }
  assert_eq(judge(true, Some(7), [own]), [])
  assert_eq(judge(false, None, []), [])
  guard judge(true, None, []) is [down] else { fail("one finding") }
  assert_true(down.contains("does not run") && down.contains("/log"), msg=down)
}

///|
/// Writes at `path` a program that answers `--version` with `said`.
async fn program(path : String, said : String) -> Unit {
  @fs.write_text(
    path,
    "#!/bin/sh\necho '\{said}'\n",
    create_mode=CreateOrTruncate,
    permission=0o755,
  )
}

///|
async test "an upgrade is the program at the path being another version: neither gone, broken nor the same one written anew" {
  @scratch.with_dir("upgrade", dir => {
    let path = "\{dir}/moonlight"
    program("\{dir}/1", "moonlight 1")
    @fs.symlink(target="1", path)
    let mut next = ""
    @async.with_task_group(group => {
      group.spawn_bg(() => {
        next = upgraded(path, running="moonlight 1", every=10)
      })
      @async.sleep(200)
      @fs.remove(path)
      @async.sleep(50)
      program("\{dir}/broken", "dyld: no such library")
      @fs.symlink(target="broken", path)
      @async.sleep(200)
      @fs.remove(path)
      program("\{dir}/again", "moonlight 1")
      @fs.symlink(target="again", path)
      @async.sleep(200)
      assert_eq(next, "")
      @fs.remove(path)
      program("\{dir}/2", "moonlight 2")
      @fs.symlink(target="2", path)
    })
    assert_eq(next, "moonlight 2")
  })
}
