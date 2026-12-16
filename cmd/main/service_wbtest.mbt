///|
/// A home of its own and a PATH that holds only stand-ins for launchctl and
/// lsof, so no test reaches this host's agent or port: launchctl keeps what
/// it was asked in `calls`, knows no service and refuses to load one once
/// where there is a file `refuse`; lsof finds `listing`.
async fn with_host(
  listing : String,
  body : async (String, async (Array[String]) -> (Int32, String)) -> Unit,
) -> Unit {
  let exe = @fs.realpath(binary())
  @scratch.with_dir("service", home => {
    let bin = home + "/bin"
    @fs.mkdir(bin)
    for
      stand in [
        (
          "launchctl",
          "echo \"$1 $2 $3\" >> '\{home}/calls'\n[ \"$1\" != print ] && { [ \"$1\" != bootstrap ] || ! /bin/rm '\{home}/refuse' 2>/dev/null; }",
        ),
        ("lsof", "printf '\{listing}'"),
      ] {
      @fs.write_text(
        "\{bin}/\{stand.0}",
        "#!/bin/sh\n\{stand.1}\n",
        create_mode=CreateOrTruncate,
        permission=0o755,
      )
    }
    body(home, args => {
      let ran = @process.run(
        exe,
        args,
        inherit_env=false,
        extra_env={ "HOME": home, "PATH": bin },
        stdin=Empty,
        stdout=Collect,
        stderr=Collect,
        accepted_exit_code=_ => true,
      )
      (ran.exit_code, ran.stdout_text())
    })
  })
}

///|
async test "service install writes the agent and loads it, show says how it is, and remove ends it" {
  with_host("", (home, run) => {
    let file = "\{home}/Library/LaunchAgents/com.github.sunfmin.moonlight.plist"
    let (code, out) = run(["service", "show"])
    assert_eq(code, 0, msg=out)
    assert_true(out.contains("\"installed\":false"), msg=out)
    let (code, out) = run(["service", "install"])
    assert_eq(code, 0, msg=out)
    assert_true(out.contains("\"url\":\"http://localhost:47127\""), msg=out)
    assert_true(@fs.read_text(file).contains("<key>KeepAlive</key>"))
    let calls = @fs.read_text(home + "/calls")
    let load = "\nbootstrap gui/"
    assert_true(calls.contains("bootout gui/"), msg=calls)
    assert_true(calls.contains(load) && calls.contains(" \{file}\n"), msg=calls)
    // Installed but not running: doctor says so.
    let (_, out) = run(["doctor"])
    assert_true(out.contains("installed but does not run"), msg=out)
    let (_, out) = run(["service", "remove"])
    assert_true(out.contains("\"removed\":true"), msg=out)
    assert_false(@fs.exists(file))
    assert_eq(run(["doctor"]).1, "{\"findings\":[]}\n")
  })
}

///|
async test "service install asks launchd again when it refuses to load the agent" {
  with_host("", (home, run) => {
    @fs.write_text(home + "/refuse", "", create_mode=CreateOrTruncate)
    let (code, out) = run(["service", "install"])
    assert_eq(code, 0, msg=out)
    let calls = @fs.read_text(home + "/calls")
    let loads = calls.split("\n").filter(call => call.has_prefix("bootstrap "))
    assert_eq(loads.count(), 2, msg=calls)
  })
}

///|
async test "doctor and service show name the process that holds the service's port, and doctor of another store does not look" {
  with_host("p4242\\ncnode\\nf6\\n", (home, run) => {
    for args in [["doctor"], ["service", "show"]] {
      let (code, out) = run(args)
      assert_eq(code, 0, msg=out)
      assert_true(
        out.contains("port 47127 is held by process 4242 (node)"),
        msg=out,
      )
    }
    let other = home + "/other.db"
    assert_eq(run(["doctor", "--db", other]).1, "{\"findings\":[]}\n")
    let (code, out) = run(["service", "install", "--db", other])
    assert_eq(code, 2, msg=out)
    assert_false(@fs.exists(home + "/Library"))
  })
}
