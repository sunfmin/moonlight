///|
/// A served binary may run with a `PATH` that holds no `rm` (the browser
/// tests start `moonlight serve` with `PATH` set to their own directory):
/// a scratch directory still goes, and the body's value comes out.
async test "a scratch directory goes, and its body's value comes out, with no rm on PATH" {
  let path = @env.get_env_var("PATH").unwrap_or("")
  let empty = @scratch.dir("scratch-path")
  defer @async.protect_from_cancel(() => @scratch.remove(empty))
  @env.set_env_var("PATH", empty)
  defer @env.set_env_var("PATH", path)
  let mut seen = ""
  let held = @scratch.with_dir("scratch-nopath", dir => {
    seen = dir
    true
  })
  assert_true(held)
  assert_false(@fs.exists(seen), msg=seen)
}

///|
/// A run ended by SIGKILL removes nothing: what it leaves is out of the
/// `/tmp` every program shares, in the `$TMPDIR` its run was given.
async test "a scratch directory is in $TMPDIR, where scratch-left.sh lists it" {
  let tmp = @env.get_env_var("TMPDIR").unwrap_or("/tmp")
  let start = "\{tmp.trim_end(chars="/")}/\{@scratch.prefix}scratch-listed."
  @scratch.with_dir("scratch-listed", dir => {
    assert_true(dir.has_prefix(start), msg=dir)
    let listed = @process.run(
      "scripts/scratch-left.sh",
      ["list"],
      // The test above points this process's own elsewhere, maybe now.
      extra_env={ "PATH": "/usr/bin:/bin" },
      stdout=Collect,
    ).stdout_text()
    assert_true(
      listed.split("\n").any(line => line == dir),
      msg="\{dir} is not in:\n\{listed}",
    )
  })
}

///|
/// A server outlives the run that started it, whose `$TMPDIR` goes with it:
/// it still checks an approval, which needs a scratch directory.
async test "a scratch directory is in /tmp where $TMPDIR names no directory" {
  let gone = @scratch.with_dir("scratch-gone", dir => dir)
  for tmpdir in [Some(gone), Some(""), None] {
    assert_eq(@scratch.base(tmpdir), "/tmp")
  }
  @scratch.with_dir("scratch-base", dir => {
    assert_eq(@scratch.base(Some(dir + "/")), dir)
  })
}
