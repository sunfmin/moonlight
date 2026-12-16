///|
/// How the name of every scratch directory starts, in `$TMPDIR`
/// (`base`): `scripts/scratch-left.sh` reads it from this line, and the gate
/// fails on one of them the tests leave.
pub let prefix : String = "moonlight-"

///|
/// `body` run on a new, empty directory of its own,
/// `<base>/<prefix><name>.<pid>.<random>`, which is removed with all it
/// holds when `body` ends, whether it returns, raises or is cancelled.
pub async fn[T] with_dir(name : StringView, body : async (String) -> T) -> T {
  let dir = dir(name)
  defer @async.protect_from_cancel(() => remove(dir))
  body(dir)
}

///|
/// A new, empty directory `<base>/<prefix><name>.<pid>.<random>`, for what
/// outlives one block (a bench its tests share): its maker removes it with
/// `remove`. A block's own is `with_dir`'s.
///
/// Not `@fs.tmpdir`'s: on macOS and Linux it takes `/tmp`, which every
/// program shares, whatever `$TMPDIR` says, and a run ended by SIGKILL leaves
/// its directories there; on Windows it takes the user's own, and serves.
/// Elsewhere a shell makes it, its `$PPID` this process; its `PATH` is the
/// system's, as a server may run with one that holds no `mktemp`.
pub async fn dir(name : StringView) -> String {
  if @env.get_env_var("OS") is Some("Windows_NT") {
    return @fs.tmpdir(prefix="\{prefix}\{name}")
  }
  let base = base(@env.get_env_var("TMPDIR"))
  let script = "PATH=/usr/bin:/bin; exec mktemp -d \"$1.$PPID.XXXXXXXX\""
  // Cancelled between the making and the answer, it would be nobody's.
  let ran = @async.protect_from_cancel(() => {
    @process.run(
      "/bin/sh",
      ["-c", script, "sh", "\{base}/\{prefix}\{name}"],
      stdout=Collect,
      stderr=Collect,
      accepted_exit_code=_ => true,
    )
  })
  guard ran.exit_code == 0 else {
    fail("no scratch directory: \{ran.stderr_text()}")
  }
  ran.stdout_text().trim_end(chars="\n").to_owned()
}

///|
/// Where a process whose `TMPDIR` is `tmpdir` makes its scratch directories:
/// there, or in `/tmp` when it names no directory, as a server's does once
/// the run that started it has ended and taken its own away.
pub async fn base(tmpdir : String?) -> String {
  match tmpdir {
    Some(tmp) if tmp != "" && @fs.exists(tmp) =>
      tmp.trim_end(chars="/").to_owned()
    _ => "/tmp"
  }
}

///|
/// Removes `dir`, a scratch directory, with all it holds, the git
/// repositories among it: git writes its objects read-only, and Windows
/// deletes a read-only file only once it is made writable, which
/// `@fs.remove` does not do and Git Bash's `rm -rf` does. It is `/bin/rm`
/// where there is one (every macOS and Linux), not `rm` through `PATH`:
/// a server may run with a `PATH` that holds none (tests/fixture.mjs).
pub async fn remove(dir : String) -> Unit {
  let rm = if @fs.exists("/bin/rm") { "/bin/rm" } else { "rm" }
  let ran = @process.run(rm, ["-rf", dir], stderr=Collect, accepted_exit_code=_ => {
    true
  })
  guard ran.exit_code == 0 else {
    fail("`rm -rf \{dir}` exited \{ran.exit_code}: \{ran.stderr_text()}")
  }
}
