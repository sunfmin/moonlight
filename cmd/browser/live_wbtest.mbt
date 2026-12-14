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
  let l = { ..no_live, platform: "ios/ipad", targets: [row], }
  assert_eq(start_body(l), { "target": compatible })
  // A key no row lists opens on the key's own target.
  assert_eq(start_body({ ..l, platform: "ios/iphone", }), {
    "target": { "platform": "ios", "deviceFamily": "iphone" },
  })
  // None chosen opens on whatever the provider picks.
  assert_eq(start_body({ ..l, platform: "", }), {})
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
