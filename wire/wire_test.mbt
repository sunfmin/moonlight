///|
/// An inspection of a list at a fractional frame, x = 10.5, beside a button.
let inspection : Json = {
  "controls": [
    {
      "element": "e-feed",
      "semanticId": "feed",
      "label": "Messages",
      "rect": { "x": 10.5, "y": 100, "width": 300, "height": 400 },
      "traits": ["scrollable"],
    },
    {
      "element": "e-send",
      "semanticId": "send",
      "label": "Send",
      "rect": { "x": 0, "y": 0, "width": 50.5, "height": 20 },
      "traits": ["button", "disabled"],
      "value": "",
    },
    "not a control",
  ],
}

///|
test "an inspection's controls keep their frames, traits and order" {
  let controls = @wire.controls_of(inspection)
  assert_eq(controls.map(c => c.semantic), ["feed", "send"])
  assert_eq(
    controls[0].rect,
    Some({ x: 10.5, y: 100, width: 300, height: 400, }),
  )
  assert_true(controls[1].has("disabled"))
  assert_false(controls[1].has("scrollable"))
  assert_eq(controls[1].label, "Send")
  assert_eq(controls[1].element, "e-send")
  assert_true(@wire.controls_of(Json::null()).is_empty())
}

///|
test "the scroll container under a point is judged by its frame as it is, never rounded" {
  let controls = @wire.controls_of(inspection)
  // Truncated to whole points the list would begin at 10 and hold 10.2.
  assert_true(@wire.scroll_container(controls, 10.2, 200) is None)
  assert_true(
    @wire.scroll_container(controls, 10.5, 200)
    is Some({ semantic: "feed", .. }),
  )
  // A frame holds its left and top edges, never its right and bottom.
  assert_true(@wire.scroll_container(controls, 310.5, 200) is None)
  assert_true(@wire.scroll_container(controls, 310.4, 499.9) is Some(_))
  // A control that does not scroll is never the container.
  assert_true(@wire.scroll_container(controls, 5, 5) is None)
}

///|
test "a scene state names its scenario, variant size, generation and frame" {
  let state = @wire.state_of({
    "scenario": "moonlight.conformance",
    "variant": { "locale": "en", "width": 390, "height": 844.5 },
    "generation": 2,
    "frame": 7,
  })
  assert_eq(state.scenario, "moonlight.conformance")
  assert_eq((state.width, state.height), (390, 844.5))
  assert_eq((state.generation, state.frame), (2, 7))
  assert_eq(@wire.no_state.frame, 0)
}

///|
test "the scenarios' variants are listed one per scenario and variant" {
  let variants = @wire.variants_of({
    "scenarios": [
      {
        "id": "a",
        "title": "A",
        "variants": [{ "locale": "en" }, { "locale": "zh" }],
      },
      { "id": "b", "title": "B", "variants": [{ "locale": "en" }] },
    ],
  })
  assert_eq(
    variants.map(v => "\{v.scenario}/\{v.title}/\{v.variant.stringify()}"),
    [
      "a/A/{\"locale\":\"en\"}", "a/A/{\"locale\":\"zh\"}", "b/B/{\"locale\":\"en\"}",
    ],
  )
  // A scene listed again keeps the title it came with first.
  let again = { ..variants[0], title: "A again", }
  assert_eq(
    @wire.scenes_in([..variants, again]).map(s => "\{s.id}/\{s.title}"),
    ["a/A", "b/B"],
  )
}

///|
test "an app lists its targets, each available with its runtime or naming its remedy" {
  let apps = @wire.apps_of({
    "apps": [
      {
        "id": "Tea (/tea)",
        "name": "Tea",
        "targets": [
          {
            "key": "ios/iphone",
            "label": "iOS · iPhone",
            "available": false,
            "remedy": "connect one",
          },
          {
            "key": "macos/mac",
            "label": "macOS · Mac",
            "target": { "platform": "macos", "accept": ["device"] },
            "available": true,
            "runtime": { "platform": "macos" },
          },
        ],
      },
    ],
  })
  guard apps is [{ id: "Tea (/tea)", name: "Tea", targets, }] else {
    fail("one app")
  }
  assert_eq(targets.map(t => (t.key, t.available, t.remedy)), [
    ("ios/iphone", false, "connect one"),
    ("macos/mac", true, ""),
  ])
  assert_eq(targets[1].runtime, { "platform": "macos" })
  assert_eq(targets[1].target, { "platform": "macos", "accept": ["device"] })
}

///|
test "a live route's answer says its session, state, loss and error" {
  let opened = @wire.answer_of(
    "{\"id\":\"live-1\",\"token\":\"t\",\"app\":{\"id\":\"Tea (/tea)\",\"name\":\"Tea\"},\"target\":{\"platform\":\"macos\"},\"runtime\":{\"platform\":\"macos\"}}",
  )
  assert_eq(
    (opened.id, opened.token, opened.error, opened.ended),
    ("live-1", "t", "", false),
  )
  assert_eq(opened.target, { "platform": "macos" })
  assert_eq((opened.app.id, opened.app.name), ("Tea (/tea)", "Tea"))
  assert_true(opened.state is None)
  let stated = @wire.answer_of(
    "{\"state\":{\"generation\":1,\"frame\":3},\"lost\":\"gone\"}",
  )
  assert_eq(stated.state.map(s => s.frame), Some(3))
  assert_eq(stated.lost, "gone")
  let ended = @wire.answer_of("{\"error\":\"over\",\"ended\":true}")
  assert_eq((ended.error, ended.ended), ("over", true))
  assert_eq(@wire.answer_of("not json").error, "")
}

///|
test "each app's scenes are named by their titles, and what an action did by its record or its refusal" {
  let scenes = @wire.scenes_of({
    "apps": [
      {
        "id": "Tea (/tea)",
        "scenarios": [{ "id": "shelf", "title": "Shelf" }, { "id": "bare" }],
      },
    ],
  })
  assert_eq(scenes.map(a => (a.app, a.scenes.map(s => (s.id, s.title)))), [
    ("Tea (/tea)", [("shelf", "Shelf"), ("bare", "bare")]),
  ])
  let did = @wire.acted_of(
    "{\"action\":{\"kind\":\"click\",\"semanticId\":\"go\"},\"outcome\":{\"changed\":[\"status\"]},\"state\":{\"frame\":4}}",
  )
  assert_eq(
    (did.kind, did.semantic, did.changed, did.frame),
    ("click", "go", true, 4),
  )
  let refused = @wire.acted_of(
    "{\"error\":\"no control\",\"reason\":\"missing-target\"}",
  )
  assert_eq((refused.error, refused.reason), ("no control", "missing-target"))
}

///|
test "a place's fragment escapes what it names, leaves out what it does not, and holds every finer one" {
  let app : @wire.Place = {
    ..@wire.no_place,
    app: "Tea & Co (/apps/茶)",
    target: "ios/iphone",
  }
  assert_eq(
    app.fragment(),
    "#page=live&app=Tea%20%26%20Co%20%28%2Fapps%2F%E8%8C%B6%29&target=ios%2Fiphone",
  )
  assert_eq(@wire.no_place.fragment(), "#page=live")
  let scene = { ..app, scenario: "list", variant: "en light 390×844", }
  assert_true(@wire.no_place.holds(app) && app.holds(scene))
  assert_false(scene.holds(app) || app.holds({ ..scene, target: "macos/mac", }))
  assert_true(@wire.lasting(app.app))
  assert_false(@wire.lasting("http://127.0.0.1:4723"))
}
