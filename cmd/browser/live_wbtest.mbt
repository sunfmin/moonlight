///|
let silent : @cmd.Emit[Msg] = @cmd.Emit(_ => @cmd.none)

///|
/// The page after each of `messages`, in order.
fn after(model : Model, messages : Array[LiveMsg]) -> Model {
  messages.fold(init=model, (m, message) => update(m, Lived(message), silent).0)
}

///|
/// A variant the provider offers, in light or dark, 390 by 844 points.
fn variant(
  appearance : String,
  locale~ : String = "en",
  id~ : String = "",
) -> Json {
  let v : Map[String, Json] = {
    "locale": Json::string(locale),
    "appearance": Json::string(appearance),
    "width": 390,
    "height": 844,
  }
  if id != "" {
    v["id"] = Json::string(id)
  }
  Json::object(v)
}

///|
/// What `state` answers: `scenario` in `variant` at `frame`.
fn stated(
  scenario : String,
  variant : Json,
  frame : Int32,
  annotation~ : String = "",
) -> LiveMsg {
  let json : Json = {
    "state": {
      "scenario": scenario,
      "variant": variant,
      "generation": 1,
      "frame": frame,
    },
    "lost": "",
    "annotation": annotation,
    "target": { "platform": "ios", "deviceFamily": "iphone" },
  }
  Stated(json.stringify())
}

///|
/// What `scenarios` answers: each scene, its title its id capitalised as
/// given, in these variants.
fn listed(scenes : Array[(String, String, Array[Json])]) -> LiveMsg {
  let rows = scenes.map(s => {
    let row : Json = { "id": s.0, "title": s.1, "variants": Json::array(s.2) }
    row
  })
  let json : Json = { "scenarios": Json::array(rows) }
  Listed(json.stringify())
}

///|
let both_looks : Array[Json] = [variant("light"), variant("dark")]

///|
/// What `/live/targets` answers of these apps, each with the platforms it has.
fn listing(apps : Array[(String, Array[String])]) -> LiveMsg {
  let rows = apps.map(app => {
    let targets = ["ios/iphone", "ipados/ipad", "macos/mac"].map(key => {
      let row : Json = {
        "key": key,
        "label": @review.target_label(key),
        "available": app.1.contains(key),
        "remedy": if app.1.contains(key) {
          ""
        } else {
          "接一台真机"
        },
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
  Discovered(json.stringify())
}

///|
/// What opening a session on `app` for `platform` answers.
fn opened(id : String, app : String, platform : String) -> String {
  let json : Json = {
    "id": id,
    "token": "t",
    "app": { "id": "\{app} (/\{app})", "name": app },
    "target": @review.target_of_key(platform),
  }
  json.stringify()
}

///|
/// The page before any session: Tea on every platform, Bean on the iPhone
/// alone.
fn two_apps() -> Model {
  after({ ..gallery, page: Live, live: no_live, }, [
    listing([
      ("Bean", ["ios/iphone"]),
      ("Tea", ["ios/iphone", "ipados/ipad", "macos/mac"]),
    ]),
  ])
}

///|
/// The session the page waits for, opened as `id`, showing frame 3 of the
/// first of two scenes, with a button, a field and a list.
fn arrived(model : Model, id : String) -> Model {
  let l = model.live
  let inspection : Json = {
    "controls": [
      {
        "element": "e1",
        "semanticId": "feed",
        "label": "Messages",
        "rect": { "x": 0, "y": 300, "width": 390, "height": 400 },
        "traits": ["scrollable"],
      },
      {
        "element": "e2",
        "semanticId": "name",
        "label": "Name",
        "rect": { "x": 0, "y": 0, "width": 390, "height": 40 },
        "traits": ["textField"],
      },
      {
        "element": "e3",
        "semanticId": "go",
        "label": "Sign in",
        "rect": { "x": 0, "y": 50, "width": 390, "height": 40 },
        "traits": ["button"],
      },
    ],
  }
  after(model, [
    Entered(l.round, true, opened(id, l.app_name, l.platform)),
    stated("sign-in", variant("light"), 3),
    Framed(3, "blob:\{id}-3", false),
    Inspected(inspection.stringify()),
    listed([("sign-in", "Sign in", both_looks), ("inbox", "Inbox", both_looks)]),
  ])
}

///|
/// The owner signed in, looking at Tea on its iPhone.
fn looking() -> Model {
  arrived(after(two_apps(), [App("Tea (/Tea)", ""), Start]), "live-1")
}

///|
/// A point noted at the middle of the frame shown, in `words`, its frame held
/// by the server as `held`.
fn noted(model : Model, words : String, held : String) -> Model {
  let id = model.live.next
  let answer : Json = { "held": held }
  let m = after(model, [
    Press(0.5, 0.25),
    Holding(id, answer.stringify()),
    Release(0.5, 0.25),
  ])
  after(m, [Write(m.live.notes.length() - 1, words)])
}

///|
test "an app opens on the platform chosen last where it has it, and on its first where it lacks it" {
  let start = two_apps()
  // Nothing is chosen for an owner who never chose, and no session opens.
  assert_true(html(start).contains("先在左边选一个 App"))
  assert_true(html(start).contains("class=\"start\" disabled"))
  let tea = after(start, [App("Tea (/Tea)", ""), Platform("macos/mac")])
  assert_eq((tea.live.app_name, tea.live.platform), ("Tea", "macos/mac"))
  assert_false(tea.live.busy)
  assert_eq(start_body(tea.live), {
    "app": "Tea (/Tea)",
    "target": { "platform": "macos", "deviceFamily": "mac" },
  })
  // Signed in, another app takes one click: it opens at once, and back on
  // the app that has the Mac, the Mac is shown again.
  let open = arrived(after(tea, [Start]), "live-1")
  let bean = after(open, [App("Bean (/Bean)", "")])
  assert_eq(
    (bean.live.id, bean.live.busy, bean.live.platform),
    ("", true, "ios/iphone"),
  )
  let page = html(arrived(bean, "live-2"))
  assert_true(page.contains("class=\"active\">iPhone</button>"), msg=page)
  assert_true(page.contains("title=\"接一台真机\""), msg=page)
  let again = after(arrived(bean, "live-2"), [App("Tea (/Tea)", "")])
  assert_eq(again.live.platform, "macos/mac")
  // One app alone needs no choice, and one chosen before is chosen again.
  let blank = { ..gallery, page: Live, live: no_live, }
  let one = after(blank, [listing([("Bean", ["ios/iphone"])])])
  assert_eq(one.live.app_name, "Bean")
  let before = { ..blank, live: { ..no_live, app: "Tea (/Tea)", }, }
  let known = after(before, [
    listing([("Bean", ["ios/iphone"]), ("Tea", ["macos/mac"])]),
    Known(true),
  ])
  assert_eq((known.live.app_name, known.live.busy), ("Tea", true))
}

///|
test "an app that does not start says why where its picture would be, and the next choice opens with no new sign-in" {
  let asked = after(two_apps(), [App("Tea (/Tea)", ""), Start])
  let failed = after(asked, [
    Entered(asked.live.round, true, "{\"error\":\"the Mac is locked\"}"),
  ])
  let page = html(failed)
  assert_true(
    page.contains("<div class=\"gate\"><p class=\"status\">the Mac is locked"),
    msg=page,
  )
  assert_true(page.contains("重新打开"), msg=page)
  assert_true(after(failed, [Platform("macos/mac")]).live.busy)
  // A passkey refused is no sign-in: the next choice only chooses.
  let refused = after(asked, [
    Entered(asked.live.round, false, "{\"error\":\"主人验证失败\"}"),
  ])
  assert_false(after(refused, [Platform("macos/mac")]).live.busy)
  assert_true(html(refused).contains("用通行密钥开始"))
}

///|
test "a session opens on the row's target, opt-in and all" {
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
  let l = { ..no_live, platform: settled(tea, ""), apps: [tea], }
  assert_eq(start_body(l), { "app": "Tea (/tea)", "target": compatible })
  // An app whose providers name no target opens for none.
  let old = { ..tea, targets: [], }
  let l = { ..no_live, platform: settled(old, "ios/iphone"), apps: [old], }
  assert_eq(start_body(l), { "app": "Tea (/tea)" })
}

///|
test "a scene of any app is found by its words, and choosing it goes there" {
  let catalogue : Json = {
    "apps": [
      {
        "id": "Bean (/Bean)",
        "scenarios": [
          { "id": "list", "title": "Three beans" },
          { "id": "empty", "title": "No beans yet" },
        ],
      },
    ],
  }
  let found = after(looking(), [
    Catalogue,
    Find("NO BEANS"),
    Catalogued(catalogue.stringify()),
  ])
  let page = html(found)
  assert_true(page.contains("No beans yet"), msg=page)
  assert_false(page.contains("Three beans"), msg=page)
  assert_false(page.contains("<button class=\"scene active\">"), msg=page)
  // Words its app's name holds too find the scene no less.
  let page = html(after(found, [Find("bean")]))
  assert_true(
    page.contains("Three beans") && page.contains("No beans yet"),
    msg=page,
  )
  assert_false(html(after(found, [Find("")])).contains("Three beans"))
  let going = after(found, [App("Bean (/Bean)", "empty")])
  assert_eq((going.live.app_name, going.live.want), ("Bean", "empty"))
  let there = after(going, [
    Entered(going.live.round, true, opened("live-2", "Bean", "ios/iphone")),
    stated("list", variant("light"), 1),
    listed([
      ("list", "Three beans", both_looks),
      ("empty", "No beans yet", both_looks),
    ]),
  ])
  assert_eq((there.live.at, there.live.busy), (2, true))
  // An app that fails to list is asked again by the next search.
  let lost = after(looking(), [Catalogue, Catalogued("")])
  assert_true(lost.live.scenes is None)
}

///|
test "the appearance and language chosen stay from scene to scene, for one that has them" {
  let german = [
    variant("light"),
    variant("light", locale="de"),
    variant("dark"),
    variant("dark", locale="de"),
  ]
  let m = after(looking(), [
    listed([
      ("sign-in", "Sign in", german),
      ("inbox", "Inbox", [variant("light")]),
      ("done", "Done", german),
    ]),
  ])
  let done = Done("select", "{}")
  let dark = after(m, [Facet(1, "de"), done, Facet(0, "dark"), done])
  assert_eq(dark.live.at, 3)
  let bare = after(dark, [Scene("inbox"), done])
  assert_eq(bare.live.at, 4)
  assert_true(html(bare).contains("title=\"这个场景没有深色\""))
  assert_eq(after(bare, [Scene("done")]).live.at, 8)
  // Two variants that only their ids tell apart are each within reach.
  let sized = after(looking(), [
    listed([
      (
        "sign-in",
        "Sign in",
        [variant("light", id="large"), variant("light", id="ax3")],
      ),
    ]),
  ])
  assert_true(html(sized).contains("aria-label=\"变体\""), msg=html(sized))
  assert_eq(after(sized, [Facet(4, "ax3")]).live.at, 1)
}

///|
test "↑ and ↓ go through the scenes, wrapping, and clicks while the app is busy end in one switch" {
  let down = (m : Model) => update(m, Step(1), silent).0
  let next = down(looking())
  assert_eq((next.live.at, next.live.busy, next.live.queued), (2, true, false))
  let twice = down(next)
  assert_eq((twice.live.at, twice.live.queued), (0, true))
  // A poll answered meanwhile moves nothing, even one naming another scene.
  let polled = after(twice, [stated("inbox", variant("dark"), 4)])
  assert_eq(polled.live.at, 0)
  let switching = after(polled, [Done("select", "{}")])
  assert_eq((switching.live.busy, switching.live.queued), (true, false))
  let settled = after(switching, [
    Done("select", "{}"),
    stated("sign-in", variant("light"), 5),
  ])
  assert_eq((settled.live.at, settled.live.busy), (0, false))
  // Moved from elsewhere, the list follows; refused, it stays where it is.
  let moved = after(settled, [stated("inbox", variant("dark"), 6)])
  assert_eq(moved.live.at, 3)
  let refused = after(moved, [
    Scene("sign-in"),
    Done("select", "{\"error\":\"no\"}"),
  ])
  assert_eq((refused.live.at, refused.live.busy), (3, false))
  // No session, no scenes to go through.
  assert_false(down(two_apps()).live.busy)
}

///|
test "only an arrow pressed alone steps, ↑ and ↓ where the list is upright" {
  let none = [false, false, false, false]
  assert_eq(arrow_step("ArrowLeft", none, upright=false), -1)
  assert_eq(arrow_step("ArrowRight", none, upright=false), 1)
  assert_eq(arrow_step("ArrowUp", none, upright=false), 0)
  assert_eq(arrow_step("ArrowUp", none, upright=true), -1)
  assert_eq(arrow_step("ArrowDown", none, upright=true), 1)
  assert_eq(arrow_step("ArrowRight", none, upright=true), 0)
  let shift = [false, false, false, true]
  assert_eq(arrow_step("ArrowRight", shift, upright=false), 0)
}

///|
/// What the messages ask of the app, by the paths requested.
async fn asked(model : Model, messages : Array[LiveMsg]) -> Array[String] {
  let cleanup = browser("")
  defer cleanup()
  let paths = []
  let mut m = model
  for message in messages {
    clear_requested()
    let (next, cmd) = update(m, Lived(message), silent)
    run_effects(cmd)
    let path = requested_after_microtasks().wait()
    if path != "" {
      paths.push(path)
    }
    m = next
  }
  paths
}

///|
extern "js" fn clear_requested() -> Unit =
  #| () => { window.requested = '' }

///|
async test "in 标注 nothing reaches the app, and in 操作 App nothing makes a note" {
  let wheel : Wheel = { x: 0.5, y: 0.6, dx: 0, dy: 120, }
  let gestures = [
    Press(0.5, 0.08),
    Drag(0.6, 0.5),
    Release(0.6, 0.5),
    Press(0.5, 0.08),
    Release(0.5, 0.08),
    Turn(wheel),
    Type("Ada"),
    Typed,
  ]
  // The first press holds the frame; no other gesture asks anything.
  assert_eq(asked(looking(), gestures), ["/live/live-1/hold"])
  let noting = after(looking(), gestures)
  assert_eq(noting.live.notes.length(), 2)
  let operating = after(looking(), [Operate(true)])
  assert_eq(asked(operating, gestures[:3].to_owned()), ["/live/live-1/act"])
  assert_eq(asked(operating, gestures[3:5].to_owned()), ["/live/live-1/act"])
  assert_eq(asked(operating, [Turn(wheel)]), ["/live/live-1/act"])
  let acted = after(operating, gestures)
  assert_eq((acted.live.notes.length(), acted.live.marked.length()), (0, 0))
}

///|
async test "a frame is let go when its last note is dropped, and not before" {
  let m = after(noted(looking(), "Lift", "h1"), [
    Press(0.1, 0.1),
    Release(0.1, 0.1),
  ])
  assert_eq(asked(m, [Drop(0)]), [])
  assert_eq(asked(m, [Drop(0), Drop(0)]), ["/held/h1/release"])
  assert_eq(asked(m, [Discard]), ["/held/h1/release"])
}

///|
test "a press says what it hit, that it hit nothing, or that nothing changed" {
  let m = after(looking(), [Operate(true)])
  let record = (id : String, changed : Array[Json], frame : Int32) => {
    let json : Json = {
      "state": { "scenario": "sign-in", "frame": frame },
      "action": { "kind": "click", "semanticId": id },
      "outcome": { "changed": Json::array(changed) },
    }
    Acted(json.stringify())
  }
  let press = [Press(0.5, 0.08), Release(0.5, 0.08)]
  let pressed = after(m, press)
  assert_true(pressed.live.busy)
  let hit = after(pressed, [record("go", ["status"], 4)])
  assert_true(html(hit).contains("刚点了「Sign in」"), msg=html(hit))
  let miss : Json = { "error": "no control", "reason": "missing-target" }
  let missed = after(pressed, [Acted(miss.stringify())])
  assert_eq(missed.live.pressed, "这里没有能点的东西")
  // No control changed: the same frame, or the same picture in a new one,
  // is no change; another picture is one.
  let still = "刚点了「Sign in」，但 App 没反应"
  assert_eq(after(pressed, [record("go", [], 3)]).live.pressed, still)
  let judged = after(pressed, [record("go", [], 4)])
  assert_eq(after(judged, [Framed(4, "blob:4", true)]).live.pressed, still)
  assert_eq(
    after(judged, [Framed(4, "blob:4", false)]).live.pressed,
    "刚点了「Sign in」",
  )
  // A field pressed takes the typing.
  let field = after(pressed, [record("name", [], 4)])
  assert_true(html(field).contains("输入到「Name」"), msg=html(field))
  assert_true(after(field, [Type("Ada"), Typed]).live.busy)
  // The wheel turned while the app is busy is sent together after.
  let wheel : Wheel = { x: 0.5, y: 0.6, dx: 0, dy: 40, }
  let turned = after(pressed, [Turn(wheel), Turn(wheel)])
  assert_true(turned.live.wheel is Some({ dy: 80.0, .. }))
  let sent = after(turned, [record("go", ["status"], 4)])
  assert_true(sent.live.busy && sent.live.wheel is None)
}

///|
test "a click on the frame is a point, a drag a box, whichever way it goes and however flat" {
  let one = after(looking(), [Press(0.5, 0.25), Release(0.501, 0.251)])
  guard one.live.notes is [point] else { fail("one note") }
  assert_eq((point.x, point.width, point.height), (0.5, 0.0, 0.0))
  let two = after(one, [Press(0.8, 0.6), Drag(0.4, 0.5), Release(0.2, 0.4)])
  guard two.live.notes is [_, box] else { fail("two notes") }
  assert_eq((box.x, box.y), (0.2, 0.4))
  assert_true((box.width - 0.6).abs() < 1.0e-9)
  assert_true((box.height - 0.2).abs() < 1.0e-9)
  assert_true(box.token != "" && box.token != point.token)
  // Both are on the one frame, which is held once.
  assert_eq((box.frame, two.live.marked.length()), (point.frame, 1))
  let flat = after(looking(), [Press(0.2, 0.5), Release(0.6, 0.5001)])
  guard flat.live.notes is [line] else { fail("one note") }
  assert_true((line.width - 0.4).abs() < 1.0e-9)
  // A pointer taken away leaves nothing behind.
  let gone = after(looking(), [Press(0.2, 0.5), Abandon])
  assert_eq((gone.live.marked.length(), gone.live.viewing), (0, 0))
}

///|
test "notes stay across scenes and apps, each on the picture it was made on, and its number leads back there" {
  let tea = noted(looking(), "Lift the title", "h1")
  // The app moves on: the marked picture stays until the owner leaves it.
  let moved = after(tea, [
    stated("sign-in", variant("light"), 4),
    Framed(4, "blob:live-1-4", false),
  ])
  assert_true(html(moved).contains("src=\"blob:live-1-3\""), msg=html(moved))
  assert_true(html(after(moved, [Resume])).contains("src=\"blob:live-1-4\""))
  let bean = arrived(after(moved, [App("Bean (/Bean)", "")]), "live-2")
  let both = noted(bean, "Too tight", "h2")
  let page = html(both)
  assert_true(page.contains("Tea · iPhone · Sign in"), msg=page)
  assert_false(page.contains("Bean · iPhone · Sign in"), msg=page)
  assert_true(page.contains("src=\"blob:live-2-3\""), msg=page)
  // Its number: the very picture, its mark on it, the app's session on its
  // way there behind it, in 标注 again.
  let back = after(both, [Operate(true), Return(0)])
  let page = html(back)
  assert_true(page.contains("src=\"blob:live-1-3\""), msg=page)
  assert_true(page.contains("Bean · iPhone · Sign in"), msg=page)
  assert_eq(
    (back.live.app_name, back.live.busy, back.live.operating),
    ("Tea", true, false),
  )
  // It stays as that session opens and goes to the note's scene.
  let opened = arrived(back, "live-3")
  assert_true(html(opened).contains("src=\"blob:live-1-3\""))
  // So it does though the app runs no more.
  let alone = after(both, [listing([("Bean", ["ios/iphone"])]), Return(0)])
  assert_true(html(alone).contains("src=\"blob:live-1-3\""))
  // A session that ends takes no note with it.
  let ended = after(both, [
    Stated("{\"error\":\"会话已结束\",\"ended\":true}"),
  ])
  assert_eq((ended.live.id, ended.live.notes.length()), ("", 2))
}

///|
test "a session ended under the page keeps its frame and unsent notes, and one sign-in goes back to the same scene with them" {
  let noted = noted(looking(), "Lift the title", "h1")
  let gone : LiveMsg = Stated("{\"error\":\"会话已结束\",\"ended\":true}")
  // A poll still under way says nothing new.
  let lost = after(noted, [
    Of("live-1", gone),
    Of("live-1", Stated("{\"error\":\"连接中断\"}")),
  ])
  assert_eq(lost.live.status, "会话已结束")
  let page = html(lost)
  for
    said in [
      "Lift the title", "blob:live-1-3", "用通行密钥继续", "1 条标注还在",
      "回到 Tea · Sign in · en light 390×844",
    ] {
    assert_true(page.contains(said), msg=page)
  }
  // Nothing reaches a session that is not there; the words go on.
  assert_false(after(lost, [Renew("reload")]).live.busy)
  let more = after(lost, [Write(0, "Lift the title 8 points")])
  // Another app, alone running, never stands in for the one it showed.
  let other = after(more, [listing([("Bean", ["ios/iphone"])]), Known(false)])
  assert_true(html(other).contains("class=\"start\" disabled"))
  let running = after(more, [listing([("Tea", ["ios/iphone"])]), Known(false)])
  assert_false(html(running).contains("class=\"start\" disabled"))
  assert_eq(start_body(running.live), {
    "app": "Tea (/Tea)",
    "target": { "platform": "ios", "deviceFamily": "iphone" },
    "scenario": "sign-in",
    "variant": lost.live.state.variant,
  })
  // Gone on, the note is still on the picture it was made on, and is sent
  // with no more to check; the scene asked for is not chosen again.
  let back = arrived(after(running, [Start]), "live-9")
  assert_false(back.live.busy)
  assert_false(html(back).contains("用通行密钥继续"))
  assert_eq(back.live.notes.map(n => n.text), ["Lift the title 8 points"])
  assert_true(back.live.ready())
  assert_true(html(after(back, [Return(0)])).contains("blob:live-1-3"))
  // An owner still signed in, as when its provider alone restarted, is
  // taken back with no press.
  assert_true(after(running, [Known(true)]).live.busy)
}

///|
test "发反馈 files every frame's notes, and what cannot be sent stays with why" {
  let tea = noted(looking(), "Lift the title", "h1")
  let bean = arrived(after(tea, [App("Bean (/Bean)", "")]), "live-2")
  let m = noted(bean, "Too tight", "h2")
  let tokens = m.live.notes.map(n => n.token)
  let wordless = after(m, [Press(0.1, 0.1), Release(0.1, 0.1)])
  let sending = after(wordless, [SaveNotes])
  assert_eq(sending.live.sending, 2)
  let filed : Json = { "annotations": [3], "project": "Tea" }
  let done = after(sending, [
    NotesSaved([tokens[0]], filed.stringify()),
    NotesSaved([tokens[1]], "{\"error\":\"store busy\"}"),
  ])
  assert_eq((done.live.sending, done.live.marked.length()), (0, 1))
  let page = html(done)
  assert_true(page.contains("已保存 · 1 条 → 查看"), msg=page)
  assert_eq(done.live.saved_projects, ["Tea"])
  assert_eq(done.live.sent, [3])
  assert_true(page.contains("没有发：store busy"), msg=page)
  assert_true(page.contains("没有发：还没写意见"), msg=page)
  // Sent again, they go, and nothing is left on the frame.
  let again = after(done, [
    SaveNotes,
    NotesSaved([tokens[1]], filed.stringify()),
  ])
  assert_eq(again.live.notes.length(), 1)
  assert_eq(after(again, [Drop(0)]).live.marked.length(), 0)
  // A frame the app had left cannot be held: its note says so and is not
  // sent.
  let late = after(looking(), [
    Press(0.5, 0.5),
    Holding(1, "{\"error\":\"标注之后画面变了\"}"),
    Release(0.5, 0.5),
    Write(0, "Lift"),
  ])
  assert_true(html(late).contains("标注之后画面变了"))
  assert_false(late.live.ready() || late.live.selected())
}

///|
test "复制上下文 makes one context of every frame, and says which of the page's numbers each holds" {
  let tea = noted(looking(), "", "h1")
  // Its words are optional, and one frame's context is copied as it came.
  assert_true(tea.live.selected() && !tea.live.ready())
  let part = (d : Int32) => {
    let json : Json = {
      "version": d,
      "discussion": d,
      "markdown": "# Context \{d}",
    }
    json.stringify()
  }
  let alone = after(tea, [Hand, Handed(1, part(7)), Pasted(true)])
  assert_eq(alone.live.context, "# Context 7")
  assert_true(html(alone).contains("讨论 #7"), msg=html(alone))
  let bean = arrived(after(tea, [App("Bean (/Bean)", "")]), "live-2")
  let m = after(noted(bean, "", "h2"), [Press(0.1, 0.1), Release(0.1, 0.1)])
  // The answers come in any order; the frames keep theirs.
  let asked = after(m, [Hand, Handed(2, part(9))])
  assert_eq((asked.live.sending, asked.live.context), (1, ""))
  let whole = after(asked, [Handed(1, part(8))]).live.context
  assert_true(whole.contains("Frame 1 of 2: Tea, Sign in."), msg=whole)
  assert_true(whole.contains("the owner's 1.\n\n# Context 8"), msg=whole)
  assert_true(whole.contains("the owner's 2, 3.\n\n# Context 9"), msg=whole)
  // One that fails says why; the rest are copied.
  let half = after(asked, [Handed(1, "{\"error\":\"gone\"}"), Pasted(false)])
  assert_true(half.live.context.contains("# Context 9"))
  assert_true(html(half).contains("没有复制：gone"))
  assert_true(html(half).contains("剪贴板不可用"))
}

///|
test "a provider before 1.4 is not annotated and says which profile it must serve" {
  let why = "提供方的协议版本是 1.3，不能标注：请把提供方升级到协议 1.4 或更高"
  let old = after(looking(), [
    stated("sign-in", variant("light"), 3, annotation=why),
  ])
  assert_true(html(old).contains(why))
  assert_eq(after(old, [Press(0.5, 0.5)]).live.marked.length(), 0)
}

///|
test "what another session answers late never shows in the one open" {
  let tea = looking()
  let first = after(tea, [App("Bean (/Bean)", "")])
  let bean = after(first, [App("Tea (/Tea)", "")])
  // The opening overtaken by a newer choice is not shown either.
  let overtaken = after(bean, [
    Entered(first.live.round, true, opened("live-2", "Bean", "ios/iphone")),
  ])
  assert_eq((overtaken.live.id, overtaken.live.app_name), ("", "Tea"))
  let open = arrived(overtaken, "live-3")
  for
    late in [
      Framed(9, "blob:late", false),
      Stated("{\"error\":\"会话已结束\",\"ended\":true}"),
    ] {
    let still = after(open, [Of("live-1", late)])
    assert_eq((still.live.id, still.live.picture), ("live-3", "blob:live-3-3"))
  }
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
  let open = { ..looking(), page: Live, }
  let beat = open.live.beat
  assert_eq(requested(open, beat), "/live/\{open.live.id}/state")
  assert_eq(requested(open, beat - 1), "")
  assert_eq(requested({ ..open, page: Projects, }, beat), "")
  let targets = requested({ ..open, live: no_live, }, no_live.beat)
  assert_true(targets.has_prefix("/live/targets"), msg=targets)
}

///|
/// The page as it runs: after `message`, its address kept at what it shows.
fn addressed(model : Model, message : LiveMsg) -> Model {
  let next = after(model, [message])
  keep_address(model, next, Lived(message))
  next
}

///|
/// The page gone to the address it has, as by a link or the history.
fn followed(model : Model) -> Model {
  let (next, _) = step(model, Follow)
  keep_address(model, next, Follow)
  next
}

///|
/// The page opened by a link, and then what `/live/targets` lists.
fn linked(apps : Array[(String, Array[String])]) -> Model {
  let blank = { ..gallery, page: Today, live: no_live, }
  after(followed(blank), [listing(apps)])
}

///|
/// The fragment that leads to this scene of Tea on its iPhone.
fn tea(scenario : String, look : String) -> String {
  let place : @wire.Place = {
    app: "Tea (/Tea)",
    target: "ios/iphone",
    scenario,
    variant: if look == "" {
      ""
    } else {
      @review.variant_key(variant(look))
    },
  }
  place.fragment()
}

///|
test "the address names the scene shown, each one chosen an entry of its own, and Back shows the one before" {
  let cleanup = browser("#page=live")
  defer cleanup()
  let open = looking()
  keep_address(open, open, Lived(Poll))
  assert_eq(fragment(), tea("sign-in", "light"))
  // Where the page settles is no entry; what is chosen is.
  assert_eq(entries(), 0)
  let inbox = addressed(open, Scene("inbox"))
  assert_eq(fragment(), tea("inbox", "light"))
  let shown = after(inbox, [
    stated("inbox", variant("light"), 4),
    Done("select", "{}"),
  ])
  let dark = addressed(shown, Facet(0, "dark"))
  assert_eq((fragment(), entries()), (tea("inbox", "dark"), 2))
  let settled = after(dark, [
    stated("inbox", variant("dark"), 5),
    Done("select", "{}"),
  ])
  go_back(tea("sign-in", "light"))
  let back = followed(settled)
  assert_eq((back.live.id, back.live.scene()), ("live-1", "sign-in"))
  assert_true(back.live.busy)
  assert_eq((fragment(), entries()), (tea("sign-in", "light"), 2))
  // Another app is another entry, which its first scene completes.
  let bean = addressed(back, App("Bean (/Bean)", ""))
  assert_eq(entries(), 3)
  let there = arrived(bean, "live-2")
  keep_address(bean, there, Lived(Poll))
  assert_true(fragment().contains("Bean") && fragment().contains("sign-in"))
  assert_eq(entries(), 3)
  // Back from it ends its session and opens the other app's again.
  go_back(tea("inbox", "dark"))
  let again = followed(there)
  assert_eq(
    (again.live.id, again.live.busy, again.live.app_name),
    ("", true, "Tea"),
  )
  let l = arrived(again, "live-3").live
  assert_eq((l.scene(), l.at), ("inbox", 3))
}

///|
test "a link opens its app, target, scenario and variant once the owner is signed in, and starts no scene already shown again" {
  let cleanup = browser(tea("inbox", "dark"))
  defer cleanup()
  let apps = [("Bean", ["ios/iphone"]), ("Tea", ["macos/mac", "ios/iphone"])]
  let page = linked(apps)
  // It chooses, and the passkey is still the owner's press.
  assert_eq(
    (page.live.app_name, page.live.platform, page.live.busy),
    ("Tea", "ios/iphone", false),
  )
  let open = arrived(after(page, [Start]), "live-1")
  assert_eq((open.live.scene(), open.live.at), ("inbox", 3))
  assert_true(open.live.busy && open.live.link is None)
  // A reload finds the session at that scene: what was typed there stays.
  let again = after(page, [Start])
  let resumed = after(again, [
    Entered(again.live.round, true, opened("live-1", "Tea", "ios/iphone")),
    listed([("sign-in", "Sign in", both_looks), ("inbox", "Inbox", both_looks)]),
    stated("inbox", variant("dark"), 9),
  ])
  assert_eq((resumed.live.at, resumed.live.busy), (3, false))
  assert_true(resumed.live.link is None)
  // The session this tab kept is resumed only where the link leads.
  let to = Some(read_place())
  assert_true(fits(opened("live-1", "Tea", "ios/iphone"), to))
  assert_false(fits(opened("live-1", "Tea", "macos/mac"), to))
  assert_false(fits(opened("live-1", "Bean", "ios/iphone"), to))
}

///|
test "a link waits for an app or a target that does not run, names it, and goes on by itself once it comes" {
  let cleanup = browser(tea("inbox", "dark"))
  defer cleanup()
  for before in [[], [("Bean", ["ios/iphone"])], [("Tea", ["macos/mac"])]] {
    let page = linked(before)
    let said = html(page)
    assert_true(said.contains("正在等 Tea"), msg=said)
    assert_true(said.contains("的 iPhone"), msg=said)
    // No app stands in, though the owner is signed in.
    let signed = after(page, [Known(true)])
    assert_false(signed.live.busy)
    let come = after(signed, [listing([("Tea", ["ios/iphone"])])])
    assert_true(come.live.busy)
    assert_eq(arrived(come, "live-1").live.at, 3)
    // Signed in while it waits, the owner presses nothing more either.
    let early = after(page, [Known(false), Start])
    let early = after(early, [
      Entered(early.live.round, true, ""),
      listing([("Tea", ["ios/iphone"])]),
    ])
    assert_true(early.live.busy)
    // One that does not open says so, and is not tried again by itself.
    let failed = after(early, [
      Entered(early.live.round, true, "{\"error\":\"the Mac is locked\"}"),
      listing([("Tea", ["ios/iphone"])]),
    ])
    assert_false(failed.live.busy)
    assert_true(html(failed).contains("the Mac is locked"))
  }
  // Another app chosen meanwhile is where the owner goes.
  let bean = after(linked([("Bean", ["ios/iphone"])]), [App("Bean (/Bean)", "")])
  assert_true(bean.live.link is None)
  assert_eq(bean.live.app_name, "Bean")
}

///|
test "a scenario or variant that is gone is said, and the first there is shown" {
  for
    case in [
      (tea("gone", "light"), 0, "已经没有链接里的场景 gone"),
      (
        tea("inbox", "sepia"),
        2,
        "已经没有链接里的变体 en sepia 390×844",
      ),
    ] {
    let (link, at, why) = case
    let cleanup = browser(link)
    defer cleanup()
    let page = after(linked([("Tea", ["ios/iphone"])]), [Start])
    let open = arrived(page, "live-1")
    assert_eq(open.live.at, at)
    // Said until the owner chooses, whatever the switch there answers.
    let shown = after(open, [Done("select", "{}")])
    assert_true(html(shown).contains(why), msg=html(shown))
    // The address is of what is shown, and Back does not lead to it again.
    keep_address(page, open, Lived(Poll))
    assert_eq(entries(), 0)
    assert_false(fragment().contains("gone") || fragment().contains("sepia"))
    let next = after(shown, [Scene(if at == 0 { "inbox" } else { "sign-in" })])
    assert_false(html(next).contains(why))
  }
}

///|
test "an app whose id is its provider's port has no link" {
  let l = { ..looking().live, app: "http://127.0.0.1:4723", }
  assert_eq(l.place(), Some(@wire.no_place))
  let page = html({ ..looking(), live: l, })
  assert_true(page.contains("class=\"link\" disabled"), msg=page)
  assert_false(html(looking()).contains("class=\"link\" disabled"))
}

///|
test "a library that loads after the link was followed starts nothing again" {
  let cleanup = browser(tea("inbox", "sepia"))
  defer cleanup()
  let blank = { ..gallery, page: Today, loading: true, live: no_live, }
  let asked = after(followed(blank), [listing([("Tea", ["ios/iphone"])]), Start])
  let open = arrived(asked, "live-1")
  keep_address(asked, open, Lived(Poll))
  let shown = after(open, [Done("select", "{}")])
  let loaded = Loaded("{\"projects\":[],\"versions\":[]}")
  let (next, _) = step(shown, loaded)
  keep_address(shown, next, loaded)
  assert_false(next.live.busy)
  assert_eq(fragment(), tea("inbox", "light"))
}

///|
test "an app that opens after another link was followed is not shown in its place" {
  let cleanup = browser(tea("inbox", "dark"))
  defer cleanup()
  let apps = [("Bean", ["ios/iphone"]), ("Tea", ["ios/iphone"])]
  let opening = after(linked(apps), [Known(true)])
  assert_true(opening.live.busy)
  go_back(
    { ..@wire.no_place, app: "Bean (/Bean)", target: "ios/iphone", }.fragment(),
  )
  let next = followed(opening)
  assert_eq((next.live.app_name, next.live.busy), ("Bean", true))
  let late = Entered(
    opening.live.round,
    true,
    opened("live-1", "Tea", "ios/iphone"),
  )
  assert_eq(after(next, [late]).live.id, "")
  assert_eq(arrived(next, "live-2").live.id, "live-2")
}

///|
test "copying the link says whether the clipboard took it" {
  let copied = html(after(looking(), [Linked(true)]))
  assert_true(copied.contains("链接已复制"), msg=copied)
  let refused = html(after(looking(), [Linked(false)]))
  assert_true(refused.contains("剪贴板不可用"), msg=refused)
  assert_false(refused.contains("链接已复制"))
}

///|
async test "the server is asked who is signed in, unless this tab keeps a session of where the page leads" {
  // What the page requests once the apps are listed, "" for nothing.
  let requested = async fn(hash : String, kept : String) -> String {
    let cleanup = browser(hash)
    defer cleanup()
    keep_session(kept)
    let blank = { ..gallery, page: Today, live: no_live, }
    let start = if hash == "" { blank } else { followed(blank) }
    let apps = listing([("Bean", ["ios/iphone"]), ("Leaf", ["ios/iphone"])])
    run_effects(step(start, Lived(apps)).1)
    requested_after_microtasks().wait()
  }
  let bean = opened("live-1", "Bean", "ios/iphone")
  assert_eq(requested("", ""), "/live")
  assert_eq(requested("", bean), "")
  // The app its link leads to does not run: what is kept says nothing.
  assert_eq(requested(tea("inbox", "dark"), bean), "/live")
}

///|
async test "while its app is waited for, the page only signs the owner in" {
  let cleanup = browser("")
  defer cleanup()
  assert_eq(live_open("", None, fresh=false), (true, ""))
  assert_eq(requested_after_microtasks().wait(), "/live")
}

///|
/// Tea's session, ended under the page with both apps running, the owner
/// signed out by a swap (ADR 0017).
fn ended_on_tea() -> Model {
  after(looking(), [
    Of("live-1", Stated("{\"error\":\"会话已结束\",\"ended\":true}")),
    listing([("Bean", ["ios/iphone"]), ("Tea", ["ios/iphone"])]),
    Known(false),
  ])
}

///|
test "another app chosen while the sign-in runs drops the one left and opens the one chosen, at its first scene" {
  // Felix, 2026-12-17, 现场 with eleven apps live: "no scenario list-loaded
  // 有一堆的 APP 没有这个". One step that kept an app's scene past a choice
  // of another: the button signs in and opens Tea at the scene it showed;
  // the owner picks Bean while the passkey is asked. That open, answered
  // later, took the page back to Tea, at Tea's scene.
  let signing = after(ended_on_tea(), [Start])
  assert_true(
    start_body(signing.live) is Object({ "scenario": String("sign-in"), .. }),
  )
  let chosen = after(signing, [App("Bean (/Bean)", "")])
  let late = after(chosen, [
    Entered(signing.live.round, true, opened("live-2", "Tea", "ios/iphone")),
  ])
  assert_eq((late.live.id, late.live.app_name), ("", "Bean"))
  // Signed in by it, the page opens the app chosen, and asks it for no scene.
  assert_true(late.live.entered && late.live.busy)
  assert_eq(start_body(late.live), {
    "app": "Bean (/Bean)",
    "target": { "platform": "ios", "deviceFamily": "iphone" },
  })
  let bean = arrived(late, "live-3")
  assert_eq(
    (bean.live.id, bean.live.app_name, bean.live.status),
    ("live-3", "Bean", ""),
  )
}

///|
test "a scene gone on from that the app has no more is said once, by its title, in the owner's words" {
  let back = after(ended_on_tea(), [
    Start,
    Entered(
      ended_on_tea().live.round + 1,
      true,
      opened("live-2", "Tea", "ios/iphone"),
    ),
  ])
  let lost : Json = {
    "state": {
      "scenario": "inbox",
      "variant": variant("light"),
      "generation": 1,
      "frame": 1,
    },
    "lost": "回不到之前的场景 sign-in（no scenario sign-in），从头开始",
    "annotation": "",
    "target": { "platform": "ios", "deviceFamily": "iphone" },
  }
  let said = after(back, [Of("live-2", Stated(lost.stringify()))])
  assert_eq(
    said.live.status,
    "Tea 已经没有「Sign in」这个场景，先显示第一个",
  )
  // Once: the next state says nothing of it.
  let again = after(said, [Of("live-2", stated("inbox", variant("light"), 2))])
  assert_eq(
    again.live.status,
    "Tea 已经没有「Sign in」这个场景，先显示第一个",
  )
}

///|
test "an open answered without its token opens no session" {
  let signing = after(ended_on_tea(), [Start])
  let json : Json = {
    "id": "live-2",
    "token": "",
    "app": { "id": "Tea (/Tea)", "name": "Tea" },
    "target": { "platform": "ios", "deviceFamily": "iphone" },
  }
  let answered = after(signing, [
    Entered(signing.live.round, true, json.stringify()),
  ])
  assert_eq((answered.live.id, answered.live.busy), ("", false))
}

///|
async test "an open answered for an app left is closed, and the one chosen is not opened before the owner signs in" {
  let signing = after(ended_on_tea(), [Start])
  let chosen = after(signing, [App("Bean (/Bean)", "")])
  let late = Entered(
    signing.live.round,
    false,
    opened("live-2", "Tea", "ios/iphone"),
  )
  assert_eq(asked(chosen, [late]), ["/live/live-2/close"])
  let waiting = after(chosen, [late])
  assert_eq(
    (waiting.live.id, waiting.live.round, waiting.live.busy),
    ("", chosen.live.round, chosen.live.busy),
  )
}

///|
test "after a scene gone on from is said, a reload of the scene shown is said in its place" {
  let back = after(ended_on_tea(), [
    Start,
    Entered(
      ended_on_tea().live.round + 1,
      true,
      opened("live-2", "Tea", "ios/iphone"),
    ),
  ])
  let lost : Json = {
    "state": {
      "scenario": "inbox",
      "variant": variant("light"),
      "generation": 1,
      "frame": 1,
    },
    "lost": "回不到之前的场景 sign-in（no scenario sign-in），从头开始",
    "annotation": "",
    "target": { "platform": "ios", "deviceFamily": "iphone" },
  }
  let reloaded : Json = {
    "state": {
      "scenario": "inbox",
      "variant": variant("light"),
      "generation": 2,
      "frame": 2,
    },
    "lost": "",
    "annotation": "",
    "target": { "platform": "ios", "deviceFamily": "iphone" },
  }
  let said = after(back, [
    Of("live-2", Stated(lost.stringify())),
    Of("live-2", Stated(reloaded.stringify())),
  ])
  assert_eq(said.live.status, "App 重载了这个场景")
}
