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
