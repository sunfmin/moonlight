///|
/// Give Node a URL and the browser APIs used by navigation. Restore the
/// globals after each test, including Node's real fetch. A delay never ends.
extern "js" fn browser(hash : String) -> () -> Unit =
  #| hash => {
  #|   const location = new URL('http://localhost/' + hash)
  #|   const globals = {
  #|     location,
  #|     history: {
  #|       pushed: 0,
  #|       pushState(_, title, url) { location.href = new URL(url, location); this.pushed++ },
  #|       replaceState(_, title, url) { location.href = new URL(url, location) }
  #|     },
  #|     sessionStorage: {
  #|       kept: {},
  #|       getItem(key) { return this.kept[key] ?? null },
  #|       setItem(key, text) { this.kept[key] = text },
  #|       removeItem(key) { delete this.kept[key] }
  #|     },
  #|     scrollY: 320,
  #|     setTimeout() {},
  #|     window: {
  #|       location, scrollTo(x, y) { globalThis.scrollY = y },
  #|       queueMicrotask: f => f(), requestAnimationFrame: f => f(0)
  #|     },
  #|     document: {
  #|       getElementById: () => ({insertBefore() {}}),
  #|       createTextNode: text => ({textContent: text}),
  #|       querySelector: () => null
  #|     },
  #|     fetch: async url => {
  #|       window.requested = url
  #|       if (url === '/review') throw new Error('offline')
  #|       return {ok: true, text: async () => '{"projects":[],"versions":[]}'}
  #|     }
  #|   }
  #|   const saved = Object.getOwnPropertyDescriptors(globalThis)
  #|   Object.assign(globalThis, globals)
  #|   return () => {
  #|     for (const key in globals) {
  #|       if (saved[key]) Object.defineProperty(globalThis, key, saved[key])
  #|       else delete globalThis[key]
  #|     }
  #|   }
  #| }

///|
extern "js" fn fragment() -> String =
  #| () => location.hash

///|
/// The entries pushed to the history since `browser`.
extern "js" fn entries() -> Int32 =
  #| () => history.pushed

///|
/// Moves to an entry of the history, as Back does.
extern "js" fn go_back(hash : String) -> Unit =
  #| hash => { location.hash = hash }

///|
fn step(model : Model, message : Msg) -> (Model, @cmd.Cmd) {
  update(model, message, @cmd.Emit(_ => @cmd.none))
}

///|
test "initial load follows a shared wall without rewriting its history entry" {
  let link = "#page=project/Sky"
  let cleanup = browser(link)
  defer cleanup()
  let (wall, _) = step(
    { ..gallery, loading: true, page: Today, },
    Loaded("{\"projects\":[],\"versions\":[]}"),
  )
  assert_true(wall.page == Wall("Sky"))
  assert_eq(fragment(), link)
  let (journal, _) = step(wall, Back)
  assert_true(journal.page == Today)
  assert_eq(fragment(), "")
}

///|
test "only a project wall reached via Projects carries that origin" {
  let cleanup = browser("#page=projects")
  defer cleanup()
  let (wall, _) = step({ ..gallery, page: Projects, }, Navigate(Wall("Sky")))
  assert_eq(fragment(), "#page=project%2FSky&from=projects")
  let (journal, _) = step(wall, Navigate(Today))
  let _ = step(journal, Navigate(Wall("Sky")))
  assert_eq(fragment(), "#page=project%2FSky")
}

///|
/// Run the returned effects on Rabbita's scheduler with just a text node.
/// The test window runs frames immediately. The fetch still uses promises.
fn run_effects(effects : @cmd.Cmd) -> Unit {
  @rabbita.new(() => {
    let (state, _) = @rabbita.create_state_with_init(
      init=_ => (gallery, effects),
      update~,
    )
    state.view(_ => @h.text(""))
  }).mount("app")
}

///|
extern "js" fn requested_after_microtasks() -> @js.Promise[String] =
  #| () => new Promise(resolve => setImmediate(() => resolve(window.requested || '')))

///|
async test "opening feedback refreshes the library and omits the default filter" {
  let cleanup = browser("")
  defer cleanup()
  let (feedback, effects) = step(gallery, Navigate(Feedback))
  run_effects(effects)
  assert_eq(requested_after_microtasks().wait(), "/library")
  assert_eq(fragment(), "#page=feedback")
  let (filtered, _) = step(feedback, Filter("已完成"))
  assert_eq(param("filter"), "已完成")
  let _ = step(filtered, Navigate(Today))
  assert_eq(fragment(), "")
}

///|
/// Whether taking `message` starts the live page's polls.
fn polls(model : Model, message : Msg) -> (Model, Bool) {
  let mut polled = false
  let send = @cmd.Emit(m => {
    if m is Lived(Poll) {
      polled = true
    }
    @cmd.none
  })
  let (next, _) = update(model, message, send)
  (next, polled)
}

///|
test "entering the live page starts its polls, pressed, loaded or by history" {
  let cleanup = browser("#page=live")
  defer cleanup()
  let empty = "{\"projects\":[],\"versions\":[]}"
  let (loaded, polled) = polls(
    { ..gallery, loading: true, page: Today, },
    Loaded(empty),
  )
  assert_true(loaded.page == Live && polled)
  // Already there, its polls run: the library's next read starts none.
  assert_false(polls(loaded, Loaded(empty)).1)
  // By history from a project, whose versions are dropped as it closes.
  let (back, polled) = polls({ ..gallery, opened: "project=Sky", }, Follow)
  assert_true(back.page == Live && polled)
  let (left, polled) = polls(back, Navigate(Today))
  assert_false(polled)
  let (pressed, polled) = polls(left, Navigate(Live))
  assert_true(pressed.page == Live && polled)
}

///|
extern "js" fn scroll_y() -> Int32 =
  #| () => scrollY

///|
test "the studio opens at the top and Back restores the gallery position" {
  let cleanup = browser("#page=project%2FSky&from=projects")
  defer cleanup()
  let before = scroll_y()
  let (studio, open) = step(gallery, Open(current.id))
  run_effects(open)
  assert_eq(scroll_y(), 0)
  let (_, back) = step(studio, Back)
  run_effects(back)
  assert_eq(scroll_y(), before)
}

///|
test "the studio's previous and next sit atop its notes, wrap, and answer the arrows" {
  let cleanup = browser("#page=project%2FSky&from=projects")
  defer cleanup()
  let ridge = { ..current, id: 3, screen: "Ridge", digest: "ridge", }
  let studio = { ..gallery, versions: [current, ridge], focus: Some(ridge.id), }
  let page = html(studio)
  let bar = page.split("class=\"desk\"").next().unwrap().to_owned()
  assert_false(bar.contains("prev") || bar.contains(" / "), msg=bar)
  assert_true(
    page.contains("<aside class=\"notes\"><div class=\"steps\">"),
    msg=page,
  )
  assert_true(page.contains("<span>2 / 2</span>"))
  // From the last, the next is the first; from there, the previous is the
  // last again.
  let (wrapped, _) = step(studio, Step(1))
  assert_eq(wrapped.focus, Some(current.id))
  let (back, _) = step(wrapped, Step(-1))
  assert_eq(back.focus, Some(ridge.id))
}

///|
test "a project's versions are read only when it or one of its versions is opened" {
  let cleanup = browser("")
  defer cleanup()
  assert_eq(wanted({ ..gallery, page: Today, }), "")
  assert_eq(wanted(gallery), "project=Sky")
  assert_eq(wanted({ ..gallery, page: Today, focus: Some(2), }), "project=Sky")
  // A version linked before it is read names itself.
  assert_eq(wanted({ ..gallery, page: Today, focus: Some(9), }), "version=9")
  // The overview's versions and the project's are held as one list.
  let ridge = { ..current, id: 3, project: "Ridge", submission: 3, }
  let overview = { ..gallery, page: Today, listed: [ridge], versions: [ridge], }
  let (opened, _) = step(
    { ..overview, focus: Some(9), },
    Opened(
      "version=9",
      ToJson::to_json({ "versions": [{ ..current, id: 9, }] }).stringify(),
    ),
  )
  assert_eq(opened.versions.map(v => v.id), [3, 9])
  assert_eq(opened.opened, "project=Sky")
  // A read the page no longer wants changes nothing.
  let (stale, _) = step(opened, Opened("project=Atlas", "{\"versions\":[]}"))
  assert_eq(stale.versions.map(v => v.id), [3, 9])
  // Closing the project drops its versions.
  let (closed, _) = step({ ..opened, focus: None, }, Opened("", ""))
  assert_eq(closed.versions.map(v => v.id), [3])
}

///|
test "a project read in flight is not asked for again" {
  let cleanup = browser("#page=project%2FSky")
  defer cleanup()
  let start = { ..gallery, opened: "", project: [], }
  let (asked, _) = step(start, Follow)
  assert_eq(asked.asking, "project=Sky")
  let (again, effects) = step(asked, Follow)
  assert_eq(again.asking, "project=Sky")
  // Only the scroll runs: no second read.
  ignore(effects)
  let (answered, _) = step(again, Opened("project=Sky", "{\"versions\":[]}"))
  assert_eq((answered.asking, answered.opened), ("", "project=Sky"))
}

///|
test "a library the server refused shows its message and fix; no answer, the local service" {
  let refusal =
    #|{"error":"this server is moonlight 0.1.13; the store is at version 12","faults":[{"code":"store_newer","message":"this server is moonlight 0.1.13; the store is at version 12","fix":"restart `moonlight serve`"}]}
  let (refused, _) = step(gallery, Loaded(refusal))
  assert_eq(
    refused.error,
    "读取失败：this server is moonlight 0.1.13; the store is at version 12。restart `moonlight serve`",
  )
  let (silent, _) = step(gallery, Loaded(""))
  assert_eq(silent.error, "读取失败，请检查本地服务")
}

///|
test "each read's versions replace what the other read held of them" {
  let cleanup = browser("")
  defer cleanup()
  let stale = { ..gallery, project: [current], listed: [current], }
  let starred = { ..current, favourite: true, }
  let body = ToJson::to_json({ "projects": [], "versions": [starred] })
  let (loaded, _) = step(stale, Loaded(body.stringify()))
  assert_true(
    loaded.versions.search_by(v => v.id == 2 && v.favourite) is Some(_),
  )
  let (opened, _) = step(
    { ..loaded, focus: None, },
    Opened(
      "project=Sky",
      ToJson::to_json({ "versions": [current] }).stringify(),
    ),
  )
  assert_true(
    opened.versions.search_by(v => v.id == 2 && !v.favourite) is Some(_),
  )
}
