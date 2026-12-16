///|
test "a session opens on the chosen row's target, opt-in and all" {
  let compatible : Json = {
    "platform": "ios",
    "deviceFamily": "ipad",
    "accept": "compatibility",
  }
  let row : @wire.Target = {
    key: "ios/ipad",
    label: "iPad",
    target: compatible,
    available: true,
    runtime: Json::null(),
    remedy: "",
  }
  let tea : @wire.App = { id: "Tea (/tea)", name: "Tea", targets: [row], }
  let l = { ..no_live, platform: "ios/ipad", apps: [tea], }
  assert_eq(start_body(l), { "app": "Tea (/tea)", "target": compatible })
  // A key no row lists opens on the key's own target.
  assert_eq(start_body({ ..l, platform: "ios/iphone", }), {
    "app": "Tea (/tea)",
    "target": { "platform": "ios", "deviceFamily": "iphone" },
  })
  // No platform chosen opens the app for none.
  assert_eq(start_body({ ..l, platform: "", }), { "app": "Tea (/tea)" })
}

///|
/// A live session over two scenes of two variants each, the scene at the
/// first.
fn two_scenes() -> Model {
  let send = @cmd.Emit(_ => @cmd.none)
  let scenarios : Json = {
    "scenarios": [
      {
        "id": "sign-in",
        "title": "Sign in",
        "variants": [variant("light"), variant("dark")],
      },
      {
        "id": "inbox",
        "title": "Inbox",
        "variants": [variant("light"), variant("dark")],
      },
    ],
  }
  let live = {
    ..gallery,
    page: Live,
    live: { ..no_live, id: "live-1", token: "t", },
  }
  let (listed, _) = update(live, Lived(Listed(scenarios.stringify())), send)
  let (shown, _) = update(listed, Lived(Stated(scene("sign-in", 1))), send)
  shown
}

///|
/// The provider's state with the scene at `scenario`, in its first variant's
/// light or second's dark.
fn scene(scenario : String, frame : Int32) -> String {
  let appearance = if frame % 2 == 1 { "light" } else { "dark" }
  let state : Json = {
    "state": {
      "scenario": scenario,
      "variant": variant(appearance),
      "generation": 1,
      "frame": frame,
    },
    "lost": "",
  }
  state.stringify()
}

///|
test "the live list shows each scene's title once, its variants under it, and previous and next atop the console" {
  let page = html(two_scenes())
  assert_eq(page.split("<small>Sign in</small>").count(), 2, msg=page)
  assert_eq(page.split("<small>Inbox</small>").count(), 2, msg=page)
  // Each scene's light row, and the scene shown.
  assert_eq(page.split("en_US light 1024×720").count(), 4, msg=page)
  assert_true(
    page.contains(
      "<button class=\"pick active\">en_US light 1024×720</button><button class=\"pick\">en_US dark 1024×720</button>",
    ),
    msg=page,
  )
  assert_true(page.contains("<aside class=\"console\"><div class=\"steps\">"))
  assert_true(page.contains("<span>1 / 4</span>"), msg=page)
  assert_false(page.contains("class=\"variants\""))
}

///|
test "the live list tells two text sizes of a variant apart by their ids" {
  let sized = (size : String) => {
    guard variant("light") is Object(v) else { panic() }
    v["id"] = Json::string("mac-light-en_US-" + size)
    Json::object(v)
  }
  let scenarios : Json = {
    "scenarios": [
      {
        "id": "sign-in",
        "title": "Sign in",
        "variants": [sized("large"), sized("accessibility3")],
      },
    ],
  }
  let send = @cmd.Emit(_ => @cmd.none)
  let (listed, _) = update(
    two_scenes(),
    Lived(Listed(scenarios.stringify())),
    send,
  )
  let page = html(listed)
  for size in ["large", "accessibility3"] {
    assert_true(
      page.contains(
        ">en_US light 1024×720 · mac-light-en_US-\{size}</button>",
      ),
      msg=page,
    )
  }
}

///|
test "three nexts clicked while the session is busy end in one switch, to the third after" {
  let send = @cmd.Emit(_ => @cmd.none)
  let (busy, _) = update(two_scenes(), Lived(Scene("reload")), send)
  let next = (m : Model) => update(m, Step(1), send).0
  // The clicks wait; the highlight and the count follow the last at once.
  let clicked = next(next(next(busy)))
  assert_eq((clicked.live.at, clicked.live.queued), (3, true))
  let page = html(clicked)
  assert_true(page.contains("<span>4 / 4</span>"), msg=page)
  assert_true(
    page.contains(
      "<button class=\"pick active\">en_US dark 1024×720</button></div></aside>",
    ),
    msg=page,
  )
  // A poll answered meanwhile, the scene still where it was, moves nothing.
  let (polled, _) = update(clicked, Lived(Stated(scene("sign-in", 3))), send)
  assert_eq(polled.live.at, 3)
  // The reload ends: one switch starts, to where the clicks ended.
  let (switching, _) = update(polled, Lived(Done("reload", "{}")), send)
  assert_eq(
    (switching.live.busy, switching.live.queued, switching.live.at),
    (true, false, 3),
  )
  let (done, _) = update(switching, Lived(Done("select", "{}")), send)
  assert_false(done.live.busy)
  let (shown, _) = update(done, Lived(Stated(scene("inbox", 4))), send)
  let page = html(shown)
  assert_true(page.contains("inbox · en_US dark 1024×720"), msg=page)
  assert_true(page.contains("<span>4 / 4</span>"))
  assert_eq(shown.live.at, 3)
}

///|
test "a switch refused leaves the list on the scene where it is" {
  let send = @cmd.Emit(_ => @cmd.none)
  let (picked, _) = update(two_scenes(), Lived(Pick(2)), send)
  let refused : Json = { "error": "没有这个场景" }
  let (back, _) = update(
    picked,
    Lived(Done("select", refused.stringify())),
    send,
  )
  assert_eq((back.live.at, back.live.busy), (0, false))
}

///|
test "the arrows step through the live variants, wrapping at the ends" {
  let send = @cmd.Emit(_ => @cmd.none)
  let (back, _) = update(two_scenes(), Step(-1), send)
  assert_eq((back.live.at, back.live.busy), (3, true))
  let (queued, _) = update(back, Step(1), send)
  assert_eq((queued.live.at, queued.live.queued), (0, true))
}

///|
/// A variant the provider offers, in light or dark.
fn variant(appearance : String) -> Json {
  { "locale": "en_US", "appearance": appearance, "width": 1024, "height": 720 }
}

///|
test "a poll naming another variant of the same scene moves the list to it" {
  let send = @cmd.Emit(_ => @cmd.none)
  let (dark, _) = update(two_scenes(), Lived(Stated(scene("sign-in", 2))), send)
  assert_eq(dark.live.at, 1)
}

///|
test "a switch that succeeds keeps the list where it was chosen" {
  let send = @cmd.Emit(_ => @cmd.none)
  let (picked, _) = update(two_scenes(), Lived(Pick(2)), send)
  let (done, _) = update(picked, Lived(Done("select", "{}")), send)
  assert_eq((done.live.at, done.live.busy), (2, false))
}

///|
test "a poll answered while a switch runs moves nothing, even one naming another scene" {
  let send = @cmd.Emit(_ => @cmd.none)
  let (picked, _) = update(two_scenes(), Lived(Pick(2)), send)
  assert_eq((picked.live.busy, picked.live.queued), (true, false))
  let (polled, _) = update(picked, Lived(Stated(scene("sign-in", 2))), send)
  assert_eq(polled.live.at, 2)
}

///|
test "the arrows do nothing in a session whose variants have not arrived" {
  let send = @cmd.Emit(_ => @cmd.none)
  let empty = {
    ..gallery,
    page: Live,
    live: { ..no_live, id: "live-1", token: "t", },
  }
  let (stepped, _) = update(empty, Step(1), send)
  assert_eq((stepped.live.at, stepped.live.busy), (0, false))
}

///|
test "only an arrow pressed alone steps" {
  let none = [false, false, false, false]
  assert_eq(arrow_step("ArrowLeft", none), -1)
  assert_eq(arrow_step("ArrowRight", none), 1)
  assert_eq(arrow_step("ArrowUp", none), 0)
  assert_eq(arrow_step("ArrowRight", [false, false, false, true]), 0)
  assert_eq(arrow_step("ArrowLeft", [true, false, false, false]), 0)
  assert_eq(arrow_step("ArrowLeft", [true, true, true, true]), 0)
}

///|
/// A live session showing frame 3 of a 390 by 844 scene, with a list the
/// app scrolls.
fn annotating() -> Model {
  let send = @cmd.Emit(_ => @cmd.none)
  let shown = two_scenes()
  let state : Json = {
    "state": {
      "scenario": "sign-in",
      "variant": {
        "locale": "en",
        "appearance": "light",
        "width": 390,
        "height": 844,
      },
      "generation": 1,
      "frame": 3,
    },
    "lost": "",
    "annotation": "",
  }
  let (stated, _) = update(shown, Lived(Stated(state.stringify())), send)
  let inspection : Json = {
    "controls": [
      {
        "element": "e-feed",
        "semanticId": "feed",
        "label": "Messages",
        "rect": { "x": 0, "y": 300, "width": 390, "height": 400 },
        "traits": ["scrollable"],
      },
    ],
  }
  let (inspected, _) = update(
    stated,
    Lived(Inspected(inspection.stringify())),
    send,
  )
  let (framed, _) = update(inspected, Lived(Framed("blob:frame-3")), send)
  framed
}

///|
test "a click on the frame drops a point and a drag draws a box, freezing the frame and nothing reaching the app" {
  let send = @cmd.Emit(_ => @cmd.none)
  let live = annotating()
  let page = html(live)
  assert_false(page.contains("截取为版本"), msg=page)
  assert_true(page.contains("拖一下画一个框"), msg=page)
  // A click: down and up at one place is a point.
  let (pressed, _) = update(live, Lived(Press(0.5, 0.25)), send)
  assert_true(frozen(pressed.live))
  let (clicked, _) = update(pressed, Lived(Release(0.501, 0.251)), send)
  assert_eq(clicked.live.notes.length(), 1)
  assert_eq((clicked.live.notes[0].x, clicked.live.notes[0].width), (0.5, 0.0))
  // A drag up and to the left is the box between the two corners.
  let (down, _) = update(clicked, Lived(Press(0.8, 0.6)), send)
  let (moved, _) = update(down, Lived(Drag(0.4, 0.5)), send)
  let (boxed, _) = update(moved, Lived(Release(0.2, 0.4)), send)
  guard boxed.live.notes is [_, box] else { fail("two notes") }
  assert_eq((box.x, box.y), (0.2, 0.4))
  assert_true(
    (box.width - 0.6).abs() < 1.0e-9 && (box.height - 0.2).abs() < 1.0e-9,
  )
  assert_true(box.token != "" && box.token != boxed.live.notes[0].token)
  // Frozen, the app is not acted on: the panel's controls and scrolls wait.
  let (acted, _) = update(boxed, Lived(Act("feed")), send)
  let (scrolled, _) = update(acted, Lived(Scroll("feed", 1)), send)
  assert_false(scrolled.live.busy)
  // A new frame is not fetched over the one the notes are on.
  let later : Json = {
    "state": {
      "scenario": "sign-in",
      "variant": {
        "locale": "en",
        "appearance": "light",
        "width": 390,
        "height": 844,
      },
      "generation": 1,
      "frame": 4,
    },
    "lost": "",
  }
  let (polled, _) = update(scrolled, Lived(Stated(later.stringify())), send)
  assert_eq((polled.live.shown, polled.live.frame), (3, "blob:frame-3"))
  let frozen_page = html(polled)
  assert_true(frozen_page.contains("class=\"box\""), msg=frozen_page)
  // «发送» waits for words on every note.
  assert_false(ready(polled.live))
  let (one, _) = update(polled, Lived(Write(0, "Lift the title")), send)
  let (both, _) = update(one, Lived(Write(1, "Tighten this group")), send)
  assert_true(ready(both.live))
  let (sending, _) = update(both, Lived(Deliver), send)
  assert_true(sending.live.busy)
  // Filed: the frame goes live, and the panel links to the notes in 反馈.
  let (sent, _) = update(
    sending,
    Lived(
      Delivered(
        "{\"annotations\":[3,4],\"versions\":[],\"project\":\"Demo\",\"checkout\":\"\"}",
      ),
    ),
    send,
  )
  assert_false(frozen(sent.live) || sent.live.busy)
  let done = html(sent)
  assert_true(done.contains("已发送 · 2 条 → 查看"), msg=done)
  assert_true(done.contains("Demo 未绑定，绑定后投递"), msg=done)
}

///|
test "a refused filing keeps the notes, and a provider before 1.4 is not annotated" {
  let send = @cmd.Emit(_ => @cmd.none)
  let live = annotating()
  let (pressed, _) = update(live, Lived(Press(0.5, 0.25)), send)
  let (noted, _) = update(pressed, Lived(Release(0.5, 0.25)), send)
  let (written, _) = update(noted, Lived(Write(0, "Lift")), send)
  let (refused, _) = update(
    written,
    Lived(Delivered("{\"error\":\"标注之后画面变了\"}")),
    send,
  )
  assert_eq(refused.live.notes.length(), 1)
  assert_true(refused.live.status.contains("画面变了"))
  let (discarded, _) = update(refused, Lived(Discard), send)
  assert_false(frozen(discarded.live))
  // A provider that names no app says which profile it must serve, and a
  // press on its frame makes nothing.
  let why = "提供方的协议版本是 1.3，不能标注：请把提供方升级到协议 1.4 或更高"
  let old = { ..discarded, live: { ..discarded.live, annotation: why, }, }
  assert_true(html(old).contains(why))
  let (pressed, _) = update(old, Lived(Press(0.5, 0.5)), send)
  assert_false(frozen(pressed.live))
}

///|
test "each scroll container of the scene gets a row whose arrows scroll it in the app" {
  let send = @cmd.Emit(_ => @cmd.none)
  let live = annotating()
  let page = html(live)
  assert_true(page.contains("class=\"scrolls\""), msg=page)
  assert_true(page.contains("↓"), msg=page)
  let (scrolling, _) = update(live, Lived(Scroll("feed", 1)), send)
  assert_true(scrolling.live.busy)
}

///|
test "a selection copies its context without words, keeps the frame frozen, and «发反馈» files on the same capture" {
  let send = @cmd.Emit(_ => @cmd.none)
  let live = annotating()
  let (pressed, _) = update(live, Lived(Press(0.2, 0.3)), send)
  let (boxed, _) = update(pressed, Lived(Release(0.6, 0.5)), send)
  // Both buttons are offered: the copy needs no words, the feedback does.
  let both = html(boxed)
  assert_true(
    both.contains("复制上下文") && both.contains("发反馈"),
    msg=both,
  )
  assert_true(selected(boxed.live) && !ready(boxed.live))
  let (copying, _) = update(boxed, Lived(Hand), send)
  assert_true(copying.live.busy)
  let (handed, _) = update(
    copying,
    Lived(
      Handed(
        "{\"project\":\"Demo\",\"version\":7,\"discussion\":2,\"markdown\":\"# Moonlight context\"}",
      ),
    ),
    send,
  )
  let (copied, _) = update(handed, Lived(Pasted(true)), send)
  assert_true(frozen(copied.live) && !copied.live.busy)
  assert_eq((copied.live.captured, copied.live.discussion), (7, 2))
  let page = html(copied)
  assert_true(
    page.contains("已复制") && page.contains("讨论 #2"),
    msg=page,
  )
  // A clipboard that refuses shows the context to copy by hand.
  let (refused, _) = update(handed, Lived(Pasted(false)), send)
  assert_true(html(refused).contains("# Moonlight context"))
  // Discarded, the next frozen frame is captured afresh.
  let (thawed, _) = update(copied, Lived(Discard), send)
  assert_eq((thawed.live.captured, thawed.live.context), (0, ""))
}

///|
test "a long drag along one axis is a box, not a point, though it barely moves on the other" {
  let send = @cmd.Emit(_ => @cmd.none)
  let (down, _) = update(annotating(), Lived(Press(0.2, 0.5)), send)
  let (flat, _) = update(down, Lived(Release(0.6, 0.5001)), send)
  guard flat.live.notes is [box] else { fail("one note") }
  assert_eq((box.x, box.y), (0.2, 0.5))
  assert_true((box.width - 0.4).abs() < 1.0e-9, msg=box.width.to_string())
}

///|
test "next walks every row of a scene once, in order, though two of its variants are equal" {
  let send = @cmd.Emit(_ => @cmd.none)
  let a = variant("light")
  let b = variant("dark")
  let c : Json = {
    "locale": "en_US",
    "appearance": "light",
    "width": 820,
    "height": 1180,
  }
  let rows = [a, b, a, c]
  let scenarios : Json = {
    "scenarios": [
      { "id": "streaks", "title": "Streaks", "variants": Json::array(rows) },
    ],
  }
  let stated = (v : Json, frame : Int32) => {
    let state : Json = {
      "state": {
        "scenario": "streaks",
        "variant": v,
        "generation": 1,
        "frame": frame,
      },
      "lost": "",
    }
    Lived(Stated(state.stringify()))
  }
  let live = {
    ..gallery,
    page: Live,
    live: { ..no_live, id: "live-1", token: "t", },
  }
  let (listed, _) = update(live, Lived(Listed(scenarios.stringify())), send)
  let mut m = update(listed, stated(a, 1), send).0
  assert_eq(m.live.at, 0)
  let visited = []
  for step in 0..<4 {
    m = update(m, Step(1), send).0
    m = update(m, Lived(Done("select", "{}")), send).0
    m = update(m, stated(rows[m.live.at], step + 2), send).0
    // The list arriving again keeps the row too.
    m = update(m, Lived(Listed(scenarios.stringify())), send).0
    visited.push(m.live.at)
  }
  assert_eq(visited, [1, 2, 3, 0])
}

///|
async test "a poll reads the open session's state, or the targets without one, and stops off the page or once a newer round began" {
  // What a poll of `beat` requests, "" for nothing.
  let requested = async fn(s : Model, beat : Int32) -> String {
    let cleanup = browser("")
    defer cleanup()
    run_effects(step(s, Lived(Beat(beat))).1)
    requested_after_microtasks().wait()
  }
  let open = { ..two_scenes(), page: Live, }
  let beat = open.live.beat
  assert_eq(requested(open, beat), "/live/\{open.live.id}/state")
  assert_eq(requested(open, beat - 1), "")
  assert_eq(requested({ ..open, page: Projects, }, beat), "")
  let targets = requested({ ..open, live: no_live, }, no_live.beat)
  assert_true(targets.has_prefix("/live/targets"), msg=targets)
}

///|
test "a session ended under the page keeps its frame and unsent notes, and one sign-in goes back to the same scene with them" {
  let send = @cmd.Emit(_ => @cmd.none)
  let step = (m : Model, l : LiveMsg) => update(m, Lived(l), send).0
  let noted = step(
    step(step(annotating(), Press(0.5, 0.25)), Release(0.5, 0.25)),
    Write(0, "Lift the title"),
  )
  let noted = {
    ..noted,
    live: { ..noted.live, app: "Tea (/Tea)", app_name: "Tea", },
  }
  let gone = "{\"error\":\"会话已结束\",\"ended\":true}"
  // A poll still under way says nothing new.
  let lost = step(
    step(noted, Of(noted.live.id, Stated(gone))),
    Of(noted.live.id, Stated("{\"error\":\"连接中断\"}")),
  )
  assert_eq(lost.live.status, "会话已结束")
  let page = html(lost)
  for
    said in [
      "Lift the title", "blob:frame-3", "用通行密钥继续", "1 条标注还在",
      "回到 Tea · sign-in · en light 390×844",
    ] {
    assert_true(page.contains(said), msg=page)
  }
  // With no provider left there are only unsent notes to go on with.
  let without = (m : Model) => {
    let none = "{\"connected\":false,\"apps\":[]}"
    html(step(m, Discovered(none)))
  }
  assert_true(without(lost).contains("用通行密钥继续"))
  let bare = annotating()
  let bare = without(step(bare, Of(bare.live.id, Stated(gone))))
  assert_true(bare.contains("没有接 App"), msg=bare)
  assert_false(bare.contains("用通行密钥继续"), msg=bare)
  // Nothing reaches a session that is not there; the words go on.
  assert_false(ready(lost.live))
  assert_false(step(lost, Scene("reload")).live.busy)
  let more = step(lost, Write(0, "Lift the title 8 points"))
  assert_eq(start_body(more.live), {
    "app": "Tea (/Tea)",
    "scenario": "sign-in",
    "variant": lost.live.state.variant,
  })
  // Another app, alone running, never stands in for the one it showed.
  let other = step(more, Discovered(listing([("Bean", ["ios/iphone"])])))
  assert_true(html(other).contains("class=\"start\" disabled"))
  let running = step(more, Discovered(listing([("Tea", ["ios/iphone"])])))
  assert_false(html(running).contains("class=\"start\" disabled"))
  let back = step(more, Opened("{\"id\":\"live-9\",\"token\":\"u\"}"))
  assert_eq(back.live.notes.map(n => n.text), ["Lift the title 8 points"])
  assert_true(back.live.status.contains("核对位置"))
  // The new session's frames come under the notes, and they can be sent.
  let shown = step(back, Stated(scene("sign-in", 5)))
  assert_eq(shown.live.shown, 5)
  assert_true(ready(shown.live))
  let later = step(shown, Stated(scene("sign-in", 7)))
  assert_eq(later.live.shown, 7)
  // Another note freezes the frame it is made on, as ever.
  let again = step(step(later, Press(0.1, 0.1)), Release(0.1, 0.1))
  assert_eq(step(again, Stated(scene("sign-in", 9))).live.shown, 7)
}

///|
/// What `/live/targets` answers of these apps, each with the targets it has.
fn listing(apps : Array[(String, Array[String])]) -> String {
  let rows = apps.map(app => {
    let targets = ["ios/iphone", "macos/mac"].map(key => {
      let row : Json = {
        "key": key,
        "label": @review.target_label(key),
        "available": app.1.contains(key),
      }
      row
    })
    let row : Json = {
      "id": "\{app.0} (/\{app.0})",
      "name": app.0,
      "targets": Json::array(targets),
    }
    row
  })
  let json : Json = { "connected": true, "apps": Json::array(rows) }
  json.stringify()
}

///|
test "with several apps the owner chooses one, then its platform, and the one chosen last is chosen again" {
  let send = @cmd.Emit(_ => @cmd.none)
  let both = listing([("Bean", ["ios/iphone"]), ("Tea", ["macos/mac"])])
  let start = { ..gallery, page: Live, live: no_live, }
  let (found, _) = update(start, Lived(Discovered(both)), send)
  let page = html(found)
  assert_true(page.contains("选一个 App…"), msg=page)
  assert_true(page.contains("class=\"start\" disabled"), msg=page)
  assert_false(page.contains("class=\"platform\""), msg=page)
  // The platform follows the app: each opens on one it has.
  let (bean, _) = update(found, Lived(App("Bean (/Bean)")), send)
  assert_eq(bean.live.platform, "ios/iphone")
  let (tea, _) = update(bean, Lived(App("Tea (/Tea)")), send)
  assert_eq(tea.live.platform, "macos/mac")
  assert_false(html(tea).contains("class=\"start\" disabled"))
  assert_false(html(tea).contains("选一个 App…"))
  // Opened again, the page knows the last app, once it runs.
  let again = { ..start, live: { ..no_live, app: "Tea (/Tea)", }, }
  let (listed, _) = update(again, Lived(Discovered(both)), send)
  assert_eq(listed.live.platform, "macos/mac")
  assert_true(picked(listed.live) is Some({ name: "Tea", .. }))
  let others = listing([("Bean", ["ios/iphone"]), ("Oak", ["macos/mac"])])
  let (gone, _) = update(listed, Lived(Discovered(others)), send)
  assert_true(picked(gone.live) is None)
  // With one app there is nothing to choose.
  let one = listing([("Bean", ["ios/iphone"])])
  let (only, _) = update(start, Lived(Discovered(one)), send)
  let page = html(only)
  assert_true(page.contains("Bean"), msg=page)
  assert_false(page.contains("class=\"app-choice\""), msg=page)
  assert_false(page.contains("class=\"start\" disabled"), msg=page)
}

///|
test "a session names its app, and what another session answers late never shows in it" {
  let send = @cmd.Emit(_ => @cmd.none)
  let opened = (id : String, app : String) => {
    let json : Json = {
      "id": id,
      "token": "t",
      "app": { "id": "\{app} (/\{app})", "name": app },
      "target": { "platform": "macos", "deviceFamily": "mac" },
    }
    Lived(Opened(json.stringify()))
  }
  let start = { ..gallery, page: Live, live: no_live, }
  let (tea, _) = update(start, opened("live-1", "Tea"), send)
  assert_true(html(tea).contains("<strong class=\"app-name\">Tea</strong>"))
  let (left, _) = update(tea, Lived(Leave), send)
  let (bean, _) = update(left, opened("live-2", "Bean"), send)
  for
    late in [
      Framed("blob:tea"),
      Stated("{\"error\":\"会话已结束\",\"ended\":true}"),
    ] {
    let (still, _) = update(bean, Lived(Of("live-1", late)), send)
    assert_eq((still.live.id, still.live.frame), ("live-2", ""))
  }
  let (shown, _) = update(bean, Lived(Of("live-2", Framed("blob:bean"))), send)
  assert_eq(shown.live.frame, "blob:bean")
  assert_true(html(shown).contains("<strong class=\"app-name\">Bean</strong>"))
}
