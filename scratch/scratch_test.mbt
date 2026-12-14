// tide-cli skeleton 25, e26db10fca1358c0: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
async test "a scratch directory is new and empty, named by the prefix, and gone after" {
  let mut seen = ""
  let held = @scratch.with_dir("scratch-test", async fn(dir) {
    seen = dir
    assert_eq(@fs.readdir(dir), [])
    @fs.mkdir("\{dir}/nested/deeper", recursive=true)
    @fs.write_text("\{dir}/nested/deeper/file", "x")
    @fs.readdir(dir)
  })
  assert_eq(held, ["nested"])
  assert_true(seen.contains("/\{@scratch.prefix}scratch-test."), msg=seen)
  assert_false(@fs.exists(seen))
}

///|
/// A test that fails after writing into its directory, as an assertion
/// does: the directory it was given.
async fn failing(seen : Ref[String]) -> Unit {
  @scratch.with_dir("scratch-failing", async fn(dir) {
    seen.val = dir
    @fs.write_text("\{dir}/file", "x")
    fail("this test fails on purpose")
  })
}

///|
async test "a test that fails still removes its scratch directory" {
  let seen = Ref("")
  let failed = try failing(seen) catch {
    Failure(why) => why
    e => fail("not the failure: \{e}")
  } noraise {
    _ => fail("the failing test passed")
  }
  assert_true(failed.contains("this test fails on purpose"), msg=failed)
  assert_true(seen.val != "")
  assert_false(@fs.exists(seen.val))
}

///|
async test "a directory made apart is the prefix's, and remove takes it with what it holds" {
  let dir = @scratch.dir("scratch-apart")
  assert_true(dir.contains("/\{@scratch.prefix}scratch-apart."), msg=dir)
  @fs.mkdir("\{dir}/a", recursive=true)
  @fs.write_text("\{dir}/a/file", "x", permission=0o444)
  @scratch.remove(dir)
  assert_false(@fs.exists(dir))
}
