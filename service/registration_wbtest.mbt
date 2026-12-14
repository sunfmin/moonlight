///|
/// The tests that run programs share the process's PATH and HOME, which one of
/// them swaps: each holds this while it runs.
let host_programs : @async.Semaphore = @async.Semaphore(1)

///|
async test "older stores accept only a unique repository of the exact name" {
  host_programs.acquire()
  defer host_programs.release()
  // Real Git trees and a project name no Developments directory holds.
  let project = "MoonlightLegacyProbe"
  @scratch.with_dir("legacy", dir => {
    let dir = @fs.realpath(dir)
    for tree in [("one", project), ("two", project), ("other", "Lake")] {
      let (name, repo) = tree
      let root = dir + "/" + name
      ignore(@process.run("git", ["init", "-q", root]))
      ignore(
        @process.run("git", [
          "-C",
          root,
          "remote",
          "add",
          "origin",
          "https://example.invalid/\{name}/\{repo}.git",
        ]),
      )
    }
    let checkout = (tree : String) => {
      name: tree,
      path: dir + "/" + tree,
      base: "main",
      proving: "proving",
    }
    let found = legacy(project, [checkout("one"), checkout("other")])
    assert_eq(found.root, dir + "/one")
    assert_eq(found.key, "example.invalid/one/\{project}")
    let refusal = (entries : Array[Checkout]) => {
      try legacy(project, entries) catch {
        Local(message) => message
        e => raise e
      } noraise {
        _ => "accepted"
      }
    }
    assert_eq(
      refusal([checkout("one"), checkout("two")]),
      "多个同名仓库，请用 moonlight ingest --repo 指定来源",
    )
    assert_eq(refusal([checkout("other")]), no_source)
  })
}
