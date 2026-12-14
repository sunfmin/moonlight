///|
/// How the name of every scratch directory starts, in the system's
/// temporary directory: `scripts/scratch-left.sh` reads it from this line,
/// and the gate fails on one of them the tests leave.
pub let prefix : String = "moonlight-"

///|
/// `body` run on a new, empty directory of its own,
/// `<tmp>/<prefix><name>.<pid>.<random>`, which is removed with all it
/// holds when `body` ends, whether it returns, raises or is cancelled.
pub async fn[T] with_dir(name : StringView, body : async (String) -> T) -> T {
  let dir = dir(name)
  defer @async.protect_from_cancel(() => remove(dir))
  body(dir)
}

///|
/// A new, empty directory `<tmp>/<prefix><name>.<pid>.<random>`, for what
/// outlives one block (a bench its tests share): its maker removes it with
/// `remove`. A block's own is `with_dir`'s.
pub async fn dir(name : StringView) -> String {
  @fs.tmpdir(prefix="\{prefix}\{name}")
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
