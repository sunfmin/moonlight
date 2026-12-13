///|
let current : @review.Version = {
  id: 2,
  project: "Sky",
  checkout: "",
  reason: "",
  screen: "Lake",
  digest: "new",
  revision: 2,
  submission: 2,
  submitted: "2026-01-01T00:00:00Z",
  favourite: false,
  approved: false,
  scenario: "",
  variant: "",
  source: "",
  target: "ios/iphone",
  eligibility: "",
  observation: {
    "target": { "platform": "ios", "deviceFamily": "iphone" },
    "runtime": {
      "platform": "ios",
      "deviceFamily": "iphone",
      "environment": "device",
      "osVersion": "26.2",
    },
    "textCategory": "large",
    "bounds": { "x": 0, "y": 0, "width": 390, "height": 844 },
    "scale": 3,
    "limitations": [],
  },
  annotations: [],
}

///|
let gallery : Model = {
  versions: [
    current,
    { ..current, id: 1, digest: "old", revision: 1, submission: 1, },
  ],
  page: Wall("Sky"),
  origin: Projects,
  focus: None,
  theme: 0,
  compare: false,
  against: 0,
  zoom: false,
  error: "",
  draft: None,
  saving: false,
  loading: false,
  filter: "全部",
  selected: 0,
  details: 0,
  waiting: [],
  toast: 0,
  minute: 0,
  verdicts: [],
  requests: [],
  owner: None,
  copied: false,
  flows: [],
  signing: false,
  live: no_live,
}

///|
fn html(model : Model) -> String {
  render(model, @cmd.Emit(_ => @cmd.none)).render_to_string()
}

///|
test "a gallery opened from projects offers a return to projects" {
  assert_true(html(gallery).contains("← 所有项目"))
  assert_true(html({ ..gallery, origin: Today, }).contains("← 今日手记"))
}

///|
test "the favourite action describes what pressing it will do" {
  assert_true(html(gallery).contains("title=\"收藏此版\""))
  let starred = { ..current, favourite: true, }
  assert_true(
    html({ ..gallery, versions: [starred], }).contains("title=\"取消收藏\""),
  )
}

///|
test "comparison brings the previous revision back beside the current image" {
  let studio = { ..gallery, focus: Some(current.id), }
  assert_false(html(studio).contains("/image/old"))
  let pair = html({ ..studio, compare: true, })
  assert_true(pair.contains("/image/old") && pair.contains("/image/new"))
  // Another host's rendering of the same revision number, listed first, is
  // not the previous revision of this target's.
  let mac = {
    ..current,
    id: 3,
    digest: "mac",
    revision: 1,
    target: "",
    observation: Json::null(),
  }
  let beside = html({
    ..studio,
    versions: [current, mac, ..gallery.versions[1:]],
    compare: true,
  })
  assert_true(
    beside.contains("<div class=\"paper\"><img src=\"/image/old\""),
    msg=beside,
  )
}

///|
test "a version shows its target and actual host, and one of another host or none is labelled history and cannot be approved" {
  let studio = { ..gallery, focus: Some(current.id), }
  let page = html(studio)
  assert_true(
    page.contains(
      "目标 iOS · iPhone　实际宿主 iOS 26.2 · iPhone 真机 · 3× · 文字 large",
    ),
    msg=page,
  )
  assert_false(page.contains("不可用于认可"))
  // A device capture is the device, never named compatibility mode.
  assert_false(page.contains("兼容模式的证据"), msg=page)
  // The old Mac rendering of the same screen, scenario and variant, kept
  // before targets: history, its approval closed, never on the wall.
  let mac : @review.Version = {
    ..current,
    id: 3,
    digest: "mac",
    revision: 1,
    submission: 0,
    target: "",
    eligibility: "unknown-provenance",
    observation: Json::null(),
  }
  let legacy = html({
    ..gallery,
    versions: [..gallery.versions, mac],
    focus: Some(3),
  })
  assert_true(
    legacy.contains(
      "不可用于认可：没有平台来源（旧图或旧版提供方），只作历史",
    ),
    msg=legacy,
  )
  assert_true(
    legacy.contains(
      "aria-label=\"认可\" title=\"认可\" class=\"tool approve\" disabled",
    ),
  )
  // A capture that names the iPhone but was drawn in an iOS app on a Mac.
  let compatible : @review.Version = {
    ..current,
    id: 4,
    digest: "compat",
    revision: 3,
    eligibility: "target-mismatch",
    observation: {
      "target": { "platform": "ios", "deviceFamily": "iphone" },
      "runtime": {
        "platform": "ios",
        "deviceFamily": "mac",
        "environment": "compatibility",
        "osVersion": "26.2",
      },
      "scale": 2,
    },
  }
  let wall = html({
    ..gallery,
    versions: [compatible, ..gallery.versions, mac],
  })
  assert_true(
    wall.contains("/image/new") && !wall.contains("/image/compat"),
    msg=wall,
  )
  // Side by side with the iPhone's version, each says where it was drawn.
  let pair = html({
    ..gallery,
    versions: [compatible, ..gallery.versions, mac],
    focus: Some(2),
    compare: true,
    against: 4,
  })
  assert_true(pair.contains("/image/compat") && pair.contains("/image/new"))
  assert_true(pair.contains("v3 · iOS · iPhone · 不可认可"), msg=pair)
  assert_true(pair.contains("Mac 兼容模式（不是真机）"))
  assert_true(pair.contains("v1 · 旧图"))
  // The same Mac host where its target accepts compatibility: it stands for
  // the iPhone, named as compatibility mode with its limitations, never as
  // the device.
  let accepted : @review.Version = {
    ..compatible,
    eligibility: "",
    observation: {
      "target": {
        "platform": "ios",
        "deviceFamily": "iphone",
        "accept": ["device", "compatibility"],
      },
      "runtime": {
        "platform": "ios",
        "deviceFamily": "mac",
        "environment": "compatibility",
        "osVersion": "26.2",
      },
      "scale": 2,
      "limitations": ["no-safe-area", "no-software-keyboard"],
    },
  }
  let shown = html({
    ..gallery,
    versions: [accepted, ..gallery.versions],
    focus: Some(4),
  })
  assert_true(shown.contains("iOS · iPhone · 兼容模式"), msg=shown)
  assert_true(
    shown.contains(
      "Mac 兼容模式（不是真机） · 2× · 近似：no-safe-area、no-software-keyboard",
    ),
    msg=shown,
  )
  assert_true(shown.contains("兼容模式的证据，不是真机"))
  assert_false(shown.contains("不可用于认可"))
}

///|
test "annotation submission requires nonblank text and no pending save" {
  let draft : Draft = { x: 0.5, y: 0.5, text: " ", token: "note", }
  for
    (text, saving, disabled) in [
      (" ", false, true),
      ("move", false, false),
      ("move", true, true),
    ] {
    let page = html({
      ..gallery,
      focus: Some(current.id),
      draft: Some({ ..draft, text, }),
      saving,
    })
    let submit = page
      .split("<button")
      .filter_map(part => {
        let tag = part.split(">").next().unwrap()
        if tag.contains("type=\"submit\"") {
          Some(tag)
        } else {
          None
        }
      })
      .next()
      .unwrap()
    assert_eq(submit.contains(" disabled"), disabled)
  }
}

///|
test "feedback follows favourites and zero unanswered notes have no badge" {
  let masthead = html(gallery)
  assert_true(masthead.contains("反馈"))
  assert_false(masthead.contains("badge"))
}

///|
let closed_note : @review.Annotation = {
  id: 1,
  x: 0.3,
  y: 0.5,
  text: "Raise the title",
  response: "",
  saved: current.submitted,
  status: "delivered",
  checkout: "atlas",
  attempt: 1,
  issue: 7,
  action: "created",
  failure: "",
  progress: "closed",
  events: [],
}

///|
test "issue details group notes by both checkout and issue number" {
  let working : @review.Event = {
    state: "working",
    detail: "worker-7",
    at: current.submitted,
  }
  let first = { ..closed_note, events: [working], }
  let annotations = [
    first,
    { ..first, id: 2, text: "Same review", action: "appended", },
    { ..closed_note, id: 3, text: "Other review", issue: 8, },
    { ..closed_note, id: 4, text: "Other checkout", checkout: "trail", },
  ]
  let page = html({
    ..gallery,
    details: 1,
    versions: [{ ..current, annotations, }],
  })
  assert_true(page.contains(closed_note.text) && page.contains("Same review"))
  // An issue-wide update appears once even when both notes received it.
  assert_eq(page.split("worker-7").count(), 2)
  assert_false(page.contains("Other review") || page.contains("Other checkout"))
}

///|
test "a closed review awaits a reply only until this annotation is handled" {
  let note = { ..closed_note, response: "Moved up", status: "handled", }
  for
    (annotation, expected) in [
      (closed_note, "已关闭，待回复"),
      (note, "已回复"),
    ] {
    let version = { ..current, annotations: [annotation], }
    let page = html({ ..gallery, page: Feedback, versions: [version], })
    assert_true(page.contains(expected))
  }
}

///|
test "a successful save clears its own draft but keeps later edits" {
  let draft : Draft = { x: 0.5, y: 0.5, text: "move", token: "one", }
  let saving = {
    ..gallery,
    draft: Some(draft),
    saving: true,
    focus: Some(current.id),
  }
  let send = @cmd.Emit(_ => @cmd.none)
  let (saved, _) = update(saving, Saved(1, Some(draft)), send)
  assert_false(html(saved).contains("class=\"editor\""))
  let (edited, _) = update(saving, Text("new edit"), send)
  let (late, _) = update(edited, Saved(1, Some(draft)), send)
  assert_true(html(late).contains("new edit"))
}

///|
test "draft previews the checkout or explains local storage before submission" {
  for
    (checkout, reason, want) in [
      ("atlas", "", "Factorium · atlas"),
      ("", "请确认来源", "保存到本地 · 请确认来源"),
    ] {
    let version = { ..current, checkout, reason, }
    let page = html({
      ..gallery,
      versions: [version],
      focus: Some(current.id),
      draft: Some({ x: 0.5, y: 0.5, text: "Note", token: "draft", }),
    })
    assert_true(page.contains(want))
  }
}

///|
test "feedback explains why a saved annotation stayed local" {
  let note = {
    ..closed_note,
    status: "local",
    checkout: "",
    issue: 0,
    attempt: 0,
    action: "",
    progress: "",
  }
  let version = { ..current, annotations: [note], reason: "请确认来源", }
  let page = html({ ..gallery, page: Feedback, versions: [version], })
  assert_true(page.contains(version.reason))
}

///|
fn verdict(
  subject : Json,
  covers : Json,
  current~ : Bool = true,
  reason~ : String = "",
  verified~ : Bool = true,
) -> @review.Verdict {
  {
    subject,
    decision: "approve",
    covers,
    at: "2026-01-02T00:00:00Z",
    verified,
    current,
    reason,
  }
}

///|
test "the studio shows who approved a version and a reopened approval's reason with its scope and next step" {
  let studio = { ..gallery, focus: Some(current.id), }
  assert_true(html(studio).contains("尚未认可"))
  let approved = html({
    ..studio,
    verdicts: [verdict(current.subject(), { "version": 2, "digest": "new" })],
  })
  assert_true(approved.contains("主人已认可"), msg=approved)
  assert_true(approved.contains("title=\"撤回认可\""))
  let reopened = html({
    ..studio,
    verdicts: [
      verdict(
        current.subject(),
        { "version": 1, "digest": "old" },
        current=false,
        reason="新版本 r2 取代了认可的 r1",
      ),
    ],
  })
  assert_true(
    reopened.contains(
      "需要重新认可：新版本 r2 取代了认可的 r1。范围：Lake。核对后点 ✓ 认可。",
    ),
    msg=reopened,
  )
  // A signature that does not verify approves nothing.
  let forged = html({
    ..studio,
    verdicts: [
      verdict(
        current.subject(),
        { "version": 2, "digest": "new" },
        verified=false,
      ),
    ],
  })
  assert_true(forged.contains("尚未认可"))
}

///|
test "an agent's request and the old approve toggle are shown while neither approves" {
  let studio = { ..gallery, focus: Some(current.id), }
  let asked = html({
    ..studio,
    requests: [
      { subject: current.subject(), note: "ready", at: "2026-01-03T00:00:00Z", },
    ],
  })
  assert_true(
    asked.contains("代理请求认可：ready。只有主人能认可。"),
    msg=asked,
  )
  assert_true(asked.contains("title=\"认可\""))
  let legacy = html({ ..studio, versions: [{ ..current, approved: true, }], })
  assert_true(
    legacy.contains("旧版认可记录，没有主人签名，不算认可。"),
  )
}

///|
test "a project's flows show their steps and the owner's verdict on each" {
  let flow : @review.Flow = {
    project: "Sky",
    flow: "save",
    title: "Save a draft",
    target: "ios/iphone",
    superseded: "",
    steps: [
      { name: "Edit", description: "", screen: "editor", state: "draft", },
      { name: "Save", description: "", screen: "editor", state: "saved", },
    ],
  }
  let page = html({
    ..gallery,
    flows: [flow],
    verdicts: [
      verdict(
        flow.subject(),
        { "steps": "a", "script": "b" },
        current=false,
        reason="动作或预期结果变了",
      ),
    ],
  })
  assert_true(page.contains("Save a draft"), msg=page)
  assert_true(page.contains("editor · saved"))
  assert_true(
    page.contains(
      "需要重新认可：动作或预期结果变了。范围：流程 Save a draft。",
    ),
  )
  // A flow its last replay does not stand for says what to do, and takes no
  // verdict.
  let unreplayed = html({
    ..gallery,
    flows: [
      {
        ..flow,
        superseded: "请在目标平台的宿主上用 trot-cli replay 重放",
      },
    ],
  })
  assert_true(unreplayed.contains("verdict superseded"), msg=unreplayed)
  assert_true(unreplayed.contains("trot-cli replay"))
  let closed = "aria-label=\"认可\" title=\"认可\" class=\"tool approve\" disabled"
  assert_true(unreplayed.contains(closed), msg=unreplayed)
  assert_false(page.contains(closed), msg=page)
}

///|
test "a live scene says what each state change did and drops a lost session" {
  let send = @cmd.Emit(_ => @cmd.none)
  let live = {
    ..gallery,
    page: Live,
    live: { ..no_live, id: "live-1", token: "t", },
  }
  let state = (generation : Int32, frame : Int32) => {
    let scene : Json = {
      "state": {
        "scenario": "moonlight.conformance",
        "variant": {
          "locale": "en",
          "appearance": "light",
          "width": 390,
          "height": 844,
        },
        "generation": generation,
        "frame": frame,
      },
      "lost": "",
    }
    scene.stringify()
  }
  let (first, _) = update(live, Lived(Stated(state(1, 1))), send)
  assert_eq(first.live.status, "")
  assert_true(
    html(first).contains(
      "moonlight.conformance · en light 390×844 · 第 1 帧",
    ),
  )
  // A new generation the owner did not ask for is the provider's reload.
  let (reloaded, _) = update(first, Lived(Stated(state(2, 2))), send)
  assert_true(reloaded.live.status.contains("重载"))
  // A reconnection says once that the scene's state was lost.
  let lost : Json = {
    "state": { "generation": 1, "frame": 1 },
    "lost": "场景已回到起点，之前的输入已丢失",
  }
  let (again, _) = update(reloaded, Lived(Stated(lost.stringify())), send)
  assert_eq(
    again.live.status,
    "场景已回到起点，之前的输入已丢失",
  )
  // A session the server no longer has ends here too, with its reason.
  let ended : Json = {
    "error": "会话已结束，场景状态已丢失",
    "ended": true,
  }
  let (gone, _) = update(again, Lived(Stated(ended.stringify())), send)
  assert_eq(gone.live.id, "")
  assert_true(html(gone).contains("会话已结束，场景状态已丢失"))
  assert_true(html(gone).contains("用通行密钥开始"))
}

///|
test "a request is shown only on its own subject, and an empty note adds no words" {
  let studio = { ..gallery, focus: Some(current.id), }
  let other : Json = { ..current, screen: "Hill", }.subject()
  let elsewhere = html({
    ..studio,
    requests: [{ subject: other, note: "hill", at: "2026-01-03T00:00:00Z", }],
  })
  assert_true(elsewhere.contains("尚未认可"), msg=elsewhere)
  let bare = html({
    ..studio,
    requests: [
      { subject: current.subject(), note: "", at: "2026-01-03T00:00:00Z", },
    ],
  })
  assert_true(
    bare.contains("代理请求认可。只有主人能认可。"),
    msg=bare,
  )
}

///|
test "a wheel turned during an action scrolls once it ends, one action at a time" {
  let send = @cmd.Emit(_ => @cmd.none)
  let busy = {
    ..gallery,
    page: Live,
    live: { ..no_live, id: "live-1", token: "t", busy: true, },
  }
  let (queued, _) = update(busy, Lived(Wheel(10.0, 20.0, 0.0, 3.0)), send)
  assert_true(queued.live.wheel is Object(_))
  // The action ends: the queued scroll is sent as the next one.
  let (scrolling, _) = update(queued, Lived(Done("act", "{}")), send)
  assert_eq((scrolling.live.busy, scrolling.live.wheel), (true, Json::null()))
  let (idle, _) = update(scrolling, Lived(Done("act", "{}")), send)
  assert_false(idle.live.busy)
}

///|
test "the feedback page shows the owner's public key to copy and pin, or that none is enrolled" {
  let inbox = { ..gallery, page: Feedback, }
  assert_true(html(inbox).contains("尚未登记主人"))
  let answer : Json = {
    "owner": {
      "credential": "c",
      "key": "ab12",
      "public_key": "MFkwEwYH",
      "enrolled": "2026-01-01T00:00:00Z",
    },
    "verdicts": [],
    "requests": [],
  }
  let owned = { ..inbox, owner: @review.owner_of(answer), }
  let shown = html(owned)
  assert_true(shown.contains("MFkwEwYH"), msg=shown)
  assert_true(shown.contains("SHA-256 ab12"), msg=shown)
  assert_true(shown.contains("复制公钥"), msg=shown)
  assert_true(html({ ..owned, copied: true, }).contains("已复制"))
  assert_true(@review.owner_of({ "owner": Json::null() }) is None)
}

///|
test "the live page opens a session only for a target a device serves, says what to connect otherwise, and shows the bound host" {
  let send = @cmd.Emit(_ => @cmd.none)
  let start = { ..gallery, page: Live, live: no_live, }
  let targets : Json = {
    "targets": [
      {
        "key": "ios/iphone",
        "label": "iOS · iPhone",
        "available": false,
        "remedy": "没有提供方在iPhone真机上运行iOS · iPhone。请在iPhone真机上启动提供方",
      },
      {
        "key": "macos/mac",
        "label": "macOS · Mac",
        "available": true,
        "runtime": {
          "platform": "macos",
          "deviceFamily": "mac",
          "environment": "device",
          "osVersion": "26.2",
        },
      },
    ],
  }
  let (found, _) = update(start, Lived(Discovered(targets.stringify())), send)
  assert_eq(found.live.platform, "macos/mac")
  let page = html(found)
  assert_true(
    page.contains("macOS · Mac　macOS 26.2 · Mac 真机"),
    msg=page,
  )
  assert_true(page.contains("iOS · iPhone（没有宿主）"))
  assert_false(page.contains("class=\"start\" disabled"))
  // The iPhone has no host here: the session is not opened, and the page
  // says what to connect.
  let (iphone, _) = update(found, Lived(Platform("ios/iphone")), send)
  let stopped = html(iphone)
  assert_true(
    stopped.contains("请在iPhone真机上启动提供方"),
    msg=stopped,
  )
  assert_true(stopped.contains("class=\"start\" disabled"))
  // A session opened for the Mac shows its target and the actual host.
  let opened : Json = {
    "id": "live-1",
    "token": "t",
    "target": { "platform": "macos", "deviceFamily": "mac" },
    "runtime": {
      "platform": "macos",
      "deviceFamily": "mac",
      "environment": "device",
      "osVersion": "26.2",
    },
  }
  let (bound, _) = update(found, Lived(Opened(opened.stringify())), send)
  let shown = html(bound)
  assert_true(
    shown.contains(
      "目标 macOS · Mac　实际宿主 macOS 26.2 · Mac 真机",
    ),
    msg=shown,
  )
  assert_true(shown.contains("换平台"))
  assert_false(shown.contains("未绑定平台"))
  let (left, _) = update(bound, Lived(Leave), send)
  assert_eq((left.live.id, left.live.platform), ("", "macos/mac"))
}

///|
test "the wheel scrolls the app only over a scroll container's frame as the provider gave it" {
  let send = @cmd.Emit(_ => @cmd.none)
  let live = {
    ..gallery,
    page: Live,
    live: { ..no_live, id: "live-1", token: "t", },
  }
  let inspection : Json = {
    "controls": [
      {
        "element": "e-feed",
        "semanticId": "feed",
        "rect": { "x": 10.5, "y": 100, "width": 300, "height": 400 },
        "traits": ["scrollable"],
      },
    ],
  }
  let (shown, _) = update(live, Lived(Inspected(inspection.stringify())), send)
  // The server's scroll judges this point outside the list (live/live.mbt).
  assert_true(@wire.scroll_container(shown.live.controls, 10.2, 200.0) is None)
  assert_true(
    @wire.scroll_container(shown.live.controls, 10.5, 200.0) is Some(_),
  )
}

///|
test "the wheels turned during an action are summed into one scroll" {
  let send = @cmd.Emit(_ => @cmd.none)
  let busy = {
    ..gallery,
    page: Live,
    live: { ..no_live, id: "live-1", token: "t", busy: true, },
  }
  let (once, _) = update(busy, Lived(Wheel(10.0, 20.0, 1.0, 3.0)), send)
  let (twice, _) = update(once, Lived(Wheel(10.0, 20.0, 0.0, 4.0)), send)
  assert_eq(
    twice.live.wheel.stringify(),
    "{\"kind\":\"scroll\",\"x\":10,\"y\":20,\"dx\":1,\"dy\":7}",
  )
}
