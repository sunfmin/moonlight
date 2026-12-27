///|
test "help selects a single page or nests commands and topics in the whole manual" {
  let book = manual().topic(@help.Topic::new("reviews", "Review a version."))
  let serve = book.command_help("serve")
  assert_true(serve.has_prefix("# `moonlight serve`\n"))
  assert_true(serve.contains("--port"))
  assert_false(serve.contains("--shot"))
  assert_eq(
    book.topic_help("reviews"),
    "# `moonlight help reviews`\n\nReview a version.\n",
  )
  let all = book.topic_help("all")
  assert_true(all.contains("#### `moonlight serve`\n"))
  assert_true(all.contains("#### `moonlight ingest`\n"))
  assert_true(all.contains("### `moonlight help reviews`\n\nReview a version."))
  try {
    ignore(book.topic_help("missing"))
    fail("accepted an unknown topic")
  } catch {
    @help.Faults(messages) =>
      assert_eq(messages, ["no topic `missing`; topics are `studio`, `reviews`"])
    e => raise e
  }
}

///|
test "served paths select commands and expand the export verb" {
  let paths = manual().paths(served=command => {
    command is Changes || command is Db
  })
  guard paths is [(Changes, "/changes", summary), (Db, "/db/export", _)] else {
    fail("expected only changes and db export")
  }
  assert_eq(summary, "Read local changes since a cursor.")
}

///|
test "unknown command help names the available commands" {
  let book = @help.Help::new("moonlight", text="Review.", commands=[
    Serve,
    Ingest,
  ])
  try {
    ignore(book.command_help("missing"))
    fail("accepted an unknown command")
  } catch {
    @help.Faults(messages) =>
      assert_eq(messages, [
        "no command `missing`; commands are `serve`, `ingest`",
      ])
    e => raise e
  }
}

///|
test "the topic index stops at sentence punctuation outside inline code" {
  let book = manual().topic(
    @help.Topic::new("screens", "Open `lake. png` at 1.5x! Pin a note."),
  )
  let index = book.index()
  assert_true(
    index.contains("- `moonlight help screens`: Open `lake. png` at 1.5x!\n"),
  )
}

///|
test "manual checks report dangling links and missing opening sentences together" {
  let book = manual()
    .topic(
      @help.Topic::new(
        "notes", "Read [screens](help:screens) and [versions](help:versions).",
      ),
    )
    .topic(@help.Topic::new("screens", "- A list item."))
    .topic(@help.Topic::new("draft", "Unfinished"))
  try {
    @help.check(book)
    fail("accepted an invalid manual")
  } catch {
    @help.Faults(messages) =>
      assert_eq(messages, [
        "topic `notes`: the link `help:versions` names no topic; topics are `studio`, `notes`, `screens`, `draft`",
        "topic `screens` does not open with a sentence", "topic `draft` does not open with a sentence",
      ])
    e => raise e
  }
}

///|
test "moonlight help lists image, which draws on demand on Moonlight's machine, and the discussion commands" {
  let index = manual().index()
  for command in ["image", "discussion", "discuss", "forward"] {
    assert_true(index.contains("moonlight \{command}"), msg=index)
  }
  let image = manual().command_help("image")
  for
    said in [
      "--box", "--point", "--out", "nothing of it is kept", "run it where Moonlight runs",
    ] {
    assert_true(image.contains(said), msg=image)
  }
}

///|
test "feedback and forward show how a director can pipe a plan" {
  let book = manual()
  for command in ["feedback", "forward"] {
    let page = book.command_help(command)
    assert_true(page.contains("--plan | ringmaster plan --crew '"), msg=page)
    assert_true(page.contains("--plan-file -"), msg=page)
  }
  let page = book.command_help("feedback")
  assert_true(page.contains("moonlight feedback --project Atlas --plan"))
  assert_true(page.contains("moonlight handle"))
  assert_true(page.contains("prints nothing and exits 0"))
}

///|
test "the manual says what agents looked for in the source: the studio's links, the waits, the app's source, the routes, the leftovers" {
  let book = manual()
  @help.check(book)
  let studio = book.topic_help("studio")
  for said in ["#version=", "#page=project/", "对照", "认可", "ArrowLeft"] {
    assert_true(studio.contains(said), msg=said)
  }
  let serve = book.command_help("serve")
  for
    said in [
      "moonlight.recording", "within 2 seconds", "no time limit", "`origin`", "GET /flows",
    ] {
    assert_true(serve.contains(said), msg=said)
  }
  assert_true(book.command_help("verdicts").contains("es light 393×852"))
  assert_true(book.index().contains("\{@scratch.prefix}<name>.<pid>."))
}
