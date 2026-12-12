///|
let current : @review.Version = {
  id: 2,
  project: "Sky",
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
