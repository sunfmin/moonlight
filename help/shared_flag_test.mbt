///|
/// A manual of a command `list` in words, a stream `watch` and a `json`
/// command `export`.
fn answering() -> @help.Help[Page] {
  let page = (name, stream, json) => {
    Page(
      @help.CommandHelp::new(
        name,
        group="Notes",
        text="Reads the notes.",
        stream~,
        json~,
      ),
    )
  }
  @help.Help::new("tool", text="Keeps notes.", commands=[
    page("list", false, false),
    page("watch", true, false),
    page("export", false, true),
  ])
}

///|
test "the whole manual lists the shared --json once, naming each command that answers JSON without it" {
  let manual = answering().manual()
  let line = "Answer the command's one JSON object, for a program to parse, in place of words."
  assert_eq(manual.split(line).count(), 2, msg=manual)
  assert_true(
    manual.contains(
      "\{line} These answer JSON with or without it: `watch`, `export`.",
    ),
    msg=manual,
  )
}

///|
test "an answer is JSON when --json is given or its own command always answers JSON" {
  let help = answering()
  assert_false(help.json(["list"]))
  assert_true(help.json(["list", "--json"]))
  assert_true(help.json(["watch"]))
  assert_true(help.json(["export"]))
}

///|
test "a --json declared by hand is refused, by the tool or by one command" {
  let own = @help.Arg::flag("json", help="Answers JSON.")
  let by_tool : @help.Help[Page] = @help.Help::new(
    "tool",
    text="Keeps notes.",
    args=[own],
    commands=[],
  )
  for manual in [by_tool, manual_of("note", [own])] {
    let faults = faults(manual)
    assert_true(
      faults.iter().any(fault => fault.contains("is declared by hand")),
      msg=faults.join("\n"),
    )
  }
}

///|
test "a blank line inside a text stays empty in words, never indented" {
  assert_eq(@help.words({ "note": "one\n\ntwo" }), "note:\n  one\n\n  two")
}
