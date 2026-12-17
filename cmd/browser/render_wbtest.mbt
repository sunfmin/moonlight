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
  current: true,
  standing: Open,
  annotations: [],
  discussions: [],
}

///|
let gallery : Model = {
  versions: [
    current,
    {
      ..current,
      id: 1,
      digest: "old",
      revision: 1,
      submission: 1,
      current: false,
    },
  ],
  projects: [
    {
      project: "Sky",
      checkout: "",
      reason: "",
      cover: 2,
      submission: 2,
      submitted: "2026-01-01T00:00:00Z",
      versions: 2,
      batch: 1,
    },
  ],
  listed: [],
  opened: "project=Sky",
  project: [],
  asking: "",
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
  owner: None,
  copied: false,
  flows: [],
  pending: [],
  pressed: "",
  signing: false,
  live: no_live,
  only: [],
  discussion: 0,
  fetching: [],
  arrived: [],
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
  let studio = {
    ..gallery,
    focus: Some(current.id),
    arrived: ["old", "new", "mac"],
  }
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
    current: false,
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
    wall.contains("/thumb/new") && !wall.contains("/thumb/compat"),
    msg=wall,
  )
  // Side by side with the iPhone's version, each says where it was drawn.
  let pair = html({
    ..gallery,
    versions: [compatible, ..gallery.versions, mac],
    focus: Some(2),
    compare: true,
    against: 4,
    arrived: ["compat", "new"],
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
  width: 0,
  height: 0,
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
/// The studio showing the current version, standing as the library answers.
fn standing(standing : @review.Standing, approved~ : Bool = false) -> Model {
  {
    ..gallery,
    focus: Some(current.id),
    versions: [{ ..current, standing, approved, }, gallery.versions[1]],
  }
}

///|
test "the studio shows who approved a version and a reopened approval's reason with its scope and next step" {
  assert_true(html(standing(Open)).contains("尚未认可"))
  let approved = html(standing(Approved("2026-01-02T00:00:00Z")))
  assert_true(approved.contains("主人已认可"), msg=approved)
  assert_true(approved.contains("title=\"撤回认可\""))
  let reopened = html(standing(Reopened("新版本 r2 取代了认可的 r1")))
  assert_true(
    reopened.contains(
      "需要重新认可：新版本 r2 取代了认可的 r1。范围：Lake。核对后点 ✓ 认可。",
    ),
    msg=reopened,
  )
}

///|
test "an agent's request and the old approve toggle are shown while neither approves" {
  let asked = html(standing(Requested("ready")))
  assert_true(
    asked.contains("代理请求认可：ready。只有主人能认可。"),
    msg=asked,
  )
  assert_true(asked.contains("title=\"认可\""))
  let legacy = html(standing(Open, approved=true))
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
    standing: Reopened("动作或预期结果变了"),
    steps: [
      { name: "Edit", description: "", screen: "editor", state: "draft", },
      { name: "Save", description: "", screen: "editor", state: "saved", },
    ],
  }
  let page = html({ ..gallery, flows: [flow], })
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
        standing: Superseded(
          "请在目标平台的宿主上用 trot-cli replay 重放",
        ),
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
  assert_true(html(first).contains("en light 390×844"), msg=html(first))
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
  assert_true(html(gone).contains("class=\"start\""))
}

///|
test "a request with an empty note adds no words" {
  let bare = html(standing(Requested("")))
  assert_true(
    bare.contains("代理请求认可。只有主人能认可。"),
    msg=bare,
  )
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
test "a session shows its target and the actual host, and one bound to none says what its notes are" {
  let shown = (target : Json) => {
    let opened : Json = {
      "id": "live-1",
      "token": "t",
      "target": target,
      "runtime": {
        "platform": "ios",
        "deviceFamily": "mac",
        "environment": "compatibility",
        "osVersion": "26.2",
      },
    }
    let start = { ..gallery, page: Live, live: no_live, }
    html(after(start, [Entered(0, true, opened.stringify())]))
  }
  let bound = shown({ "platform": "ios", "deviceFamily": "iphone" })
  assert_true(
    bound.contains(
      "目标 iOS · iPhone　实际宿主 iOS 26.2 · Mac 兼容模式（不是真机）",
    ),
    msg=bound,
  )
  assert_false(bound.contains("未绑定平台"))
  assert_true(shown(Json::null()).contains("未绑定平台"))
}

///|
/// The current version with a discussion on a box, its entries as an agent
/// wrote them, one change shown after on version 5.
fn discussed() -> Model {
  let entry : @review.Entry = {
    id: 1,
    kind: "proposal",
    text: "Lift the title 8 points",
    agent: "claude-code",
    session: "",
    proposal: 0,
    commit: "",
    after: 0,
    annotation: 0,
    checkout: "",
    issue: 0,
    at: "2026-01-01T00:00:00Z",
  }
  let discussion : @review.Discussion = {
    id: 4,
    version: current.id,
    marks: [{ x: 0.1, y: 0.2, width: 0.3, height: 0.1, text: "Title", }],
    at: "2026-01-01T00:00:00Z",
    entries: [
      entry,
      {
        ..entry,
        id: 2,
        kind: "decision",
        text: "Lift it",
        proposal: 1,
        session: "/tmp/s.jsonl",
      },
      {
        ..entry,
        id: 3,
        kind: "change",
        text: "Lifted",
        commit: "abc123def456",
        after: 5,
      },
      { ..entry, id: 4, kind: "summary", text: "Done", },
    ],
  }
  let after = {
    ..current,
    id: 5,
    screen: "Other",
    digest: "after",
    revision: 1,
    discussions: [],
  }
  {
    ..gallery,
    versions: [{ ..current, discussions: [discussion], }, after],
    page: Feedback,
  }
}

///|
test "the studio draws a discussion's box on its version, opens its timeline, and a change opens the before and after" {
  let opened = { ..discussed(), focus: Some(current.id), discussion: 4, }
  let page = html(opened)
  assert_true(page.contains("class=\"box discussion active\""), msg=page)
  for
    said in [
      "讨论 · 1", "#4 · 4 条记录 · Title", "方案", "Lift the title 8 points",
      "决定", "Agent 记录", "选的是方案 #1", "会话 /tmp/s.jsonl", "abc123def4",
      "对照前后 · 版本 5", "摘要",
    ] {
    assert_true(page.contains(said), msg=said)
  }
  // The change's after-version opens beside the version it was made on,
  // though it is another screen's.
  let shown = html({
    ..opened,
    focus: Some(5),
    compare: true,
    against: current.id,
    arrived: ["new", "after"],
  })
  assert_true(
    shown.contains("/image/new") && shown.contains("/image/after"),
    msg=shown,
  )
}

///|
test "反馈 lists every discussion by time in its «讨论» group" {
  let page = html(discussed())
  assert_true(page.contains("<h2>讨论</h2>"), msg=page)
  assert_true(page.contains("讨论 #4 · 4 条记录"), msg=page)
  assert_true(page.contains("摘要：Done"), msg=page)
}

///|
test "an opened discussion with no entries yet says the agent has written nothing" {
  let shown = discussed()
  let empty = {
    ..shown,
    versions: shown.versions.map(v => {
      ..v,
      discussions: v.discussions.map(d => { ..d, entries: [], }),
    }),
    focus: Some(current.id),
    discussion: 4,
  }
  let page = html(empty)
  assert_true(page.contains("代理还没有记录"), msg=page)
  assert_false(page.contains("class=\"timeline\""), msg=page)
}

///|
test "lists show each version's thumbnail, read lazily, and only the version opened its original, once it arrived" {
  let projects = html({ ..gallery, page: Projects, })
  // One cover for the project, its latest submission's first version.
  assert_true(
    projects.contains("<img loading=\"lazy\" src=\"/thumb/new\" alt=\"Lake\">") &&
    !projects.contains("/thumb/old") &&
    !projects.contains("/image/") &&
    projects.contains("2 个版本"),
    msg=projects,
  )
  let opened = { ..gallery, focus: Some(current.id), }
  let waiting = html(opened)
  assert_true(waiting.contains("srcset=\"/thumb/new 0.25x\""), msg=waiting)
  assert_false(waiting.contains("/image/"), msg=waiting)
  let studio = html({ ..opened, arrived: ["new"], })
  assert_true(studio.contains("<img src=\"/image/new\""), msg=studio)
  assert_false(studio.contains("srcset"), msg=studio)
  assert_false(studio.contains("/image/old"), msg=studio)
}

///|
test "a serve with no provider says so on the live page and offers no sign-in" {
  let send = @cmd.Emit(_ => @cmd.none)
  let start = { ..gallery, page: Live, live: no_live, }
  // Until the server answers, the sign-in waits.
  assert_true(html(start).contains("class=\"start\" disabled"))
  let answered = (s : Model, body : Json) => {
    update(s, Lived(Discovered(body.stringify())), send).0
  }
  // A first answer lost on the way offers it: no serve said it has none.
  assert_true(
    html(answered(start, Json::null())).contains("用通行密钥开始"),
  )
  let none = answered(start, { "connected": false, "apps": [] })
  let page = html(none)
  assert_true(page.contains("没有接 App"), msg=page)
  assert_true(page.contains("--provider http://127.0.0.1:"), msg=page)
  assert_true(page.contains("tide-xcode live &lt;dir&gt;"), msg=page)
  assert_false(page.contains("用通行密钥开始"), msg=page)
  assert_false(page.contains("class=\"start\""), msg=page)
  // A provider that starts later offers it, its target chosen, with no
  // reload of the page; an answer lost on the way changes nothing.
  let one : Json = {
    "connected": true,
    "apps": [
      {
        "id": "Tea",
        "name": "Tea",
        "targets": [{ "key": "ios/iphone", "label": "iOS", "available": true }],
      },
    ],
  }
  let some = answered(none, one)
  for s in [some, answered(some, Json::null())] {
    assert_eq(s.live.platform, "ios/iphone")
    assert_true(html(s).contains("用通行密钥开始"))
    assert_false(html(s).contains("class=\"start\" disabled"))
  }
  // The last provider gone ends the session: why stays beside how to start one.
  let opened : Json = { "id": "live-1", "token": "t" }
  let (session, _) = update(
    some,
    Lived(Entered(0, true, opened.stringify())),
    send,
  )
  let gone : Json = {
    "error": "会话已结束，场景状态已丢失",
    "ended": true,
  }
  let (ended, _) = update(session, Lived(Stated(gone.stringify())), send)
  let left = html(answered(ended, { "connected": false, "apps": [] }))
  assert_true(
    left.contains("会话已结束，场景状态已丢失"),
    msg=left,
  )
  assert_true(left.contains("没有接 App"), msg=left)
}

///|
/// A pending decision on the current version, as `GET /pending` answers it.
fn waiting_current(stale~ : String = "") -> Waiting {
  {
    id: 7,
    subject: current.subject(),
    name: "Sky · Lake · iOS · iPhone",
    decision: "approve",
    covers: { "version": current.id, "digest": current.digest },
    sha256: "ab",
    stale,
  }
}

///|
test "a decision waiting for the passkey is shown as waiting, never as an approval, and ✓ takes it out" {
  let page = html({
    ..standing(Pending("approve")),
    pending: [waiting_current()],
  })
  assert_true(
    page.contains(
      "已决定认可，等待通行密钥：签名前不算认可。",
    ),
    msg=page,
  )
  assert_true(page.contains("去待签名"))
  assert_true(page.contains("title=\"取出待签的决定\""))
  assert_true(!page.contains("主人已认可"))
}

///|
test "待签名 lists each decision with its picture and count, a stale one marked, and the press for those that stand" {
  let stale = {
    ..waiting_current(stale="新版本 r2 取代了认可的 r1"),
    id: 8,
  }
  let page = html({
    ..gallery,
    page: Signing,
    pending: [waiting_current(), stale],
  })
  assert_true(page.contains("/thumb/" + current.digest), msg=page)
  assert_true(page.contains("Sky · Lake · iOS · iPhone"))
  assert_true(
    page.contains(
      "已过时，不会签名：新版本 r2 取代了认可的 r1",
    ),
  )
  assert_true(page.contains("将签名 1 项；1 项已过时，不签"))
  assert_true(page.contains("用通行密钥签名 1 项"))
  assert_eq(
    listed_members({ ..gallery, pending: [waiting_current(), stale], }),
    "{\"members\":[{\"id\":7,\"sha256\":\"ab\"},{\"id\":8,\"sha256\":\"ab\"}]}",
  )
  let empty = html({ ..gallery, page: Signing, })
  assert_true(empty.contains("没有待签名的决定"), msg=empty)
}

///|
test "the press is off while nothing stands or a signing is in flight, and pressing it starts one" {
  let stale = waiting_current(stale="新版本 r2 取代了认可的 r1")
  let press = (m : Model) => {
    let page = html({ ..m, page: Signing, })
    guard page.split("<button class=\"press\"").collect() is [_, after] else {
      fail("no press in \{page}")
    }
    guard after.split(">").collect() is [tag, ..] else { fail("no tag") }
    tag.to_owned()
  }
  assert_true(press({ ..gallery, pending: [stale], }).contains("disabled"))
  assert_true(
    press({ ..gallery, pending: [waiting_current()], signing: true, }).contains(
      "disabled",
    ),
  )
  assert_false(
    press({ ..gallery, pending: [waiting_current()], }).contains("disabled"),
  )
  let (sealing, _) = step({ ..gallery, pending: [waiting_current()], }, Seal)
  assert_true(sealing.signing)
  // The ✓'s take-out names the decision on its own subject, not another's.
  let other = { ..waiting_current(), id: 9, subject: Json::string("other"), }
  let m = { ..gallery, pending: [other, waiting_current()], }
  assert_eq(waiting_on(m, current.subject()).map(w => w.id), Some(7))
}
