///|
test "the studio needs the opened original first, then the next and the previous" {
  let row = (id : Int32, digest : String) => {
    ..current,
    id,
    digest,
    screen: digest,
  }
  let rows = [row(1, "a"), row(2, "b"), row(3, "c"), row(4, "d")]
  let model = { ..gallery, versions: rows, }
  assert_eq(needed(model), [])
  let opened = { ..model, focus: Some(2), }
  assert_eq(needed(opened), ["b"])
  let (fetching, _) = fetch_originals(opened, @cmd.Emit(_ => @cmd.none))
  assert_eq(fetching.fetching, ["b"])
  let (arrived, _) = step(fetching, Arrived("b"))
  assert_eq(needed(arrived), ["c", "a"])
  // One here already is not fetched again, and the list wraps.
  assert_eq(needed({ ..arrived, focus: Some(1), arrived: ["a", "b"], }), ["d"])
  // Nothing beside it.
  assert_eq(needed({ ..opened, versions: [rows[1]], arrived: ["b"], }), [])
}

///|
test "a comparison needs both its originals before its neighbours" {
  let compared = { ..gallery, focus: Some(current.id), compare: true, }
  assert_eq(needed(compared), ["new", "old"])
}

///|
/// A browser whose images settle only as the test says: the one of `broken`
/// fails at once, any other stays in flight.
extern "js" fn images(broken : String) -> () -> Unit =
  #| broken => {
  #|   const saved = [globalThis.window, globalThis.Image]
  #|   globalThis.window = {}
  #|   globalThis.Image = class {
  #|     set src(url) { if (url === '/image/' + broken) this.onerror() }
  #|   }
  #|   return () => { [globalThis.window, globalThis.Image] = saved }
  #| }

///|
async test "an original that cannot be read shows as broken, never as its thumbnail, and one given up is not shown" {
  let cleanup = images("new")
  defer cleanup()
  let slow = fetch_original("old")
  keep_fetching(["new"])
  assert_false(slow.wait())
  assert_true(fetch_original("new").wait())
  let opened = { ..gallery, focus: Some(current.id), }
  let page = html(step(opened, Arrived("new")).0)
  assert_true(page.contains("<img src=\"/image/new\""), msg=page)
  assert_false(page.contains("srcset"), msg=page)
}
