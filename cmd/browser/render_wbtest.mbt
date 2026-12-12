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
