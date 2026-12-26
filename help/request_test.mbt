///|
/// A command that is its help.
priv struct Page(@help.CommandHelp)

///|
impl @help.Command for Page with fn help(self) {
  self.0
}

///|
/// The manual of the one command `name`, with `args`.
fn manual_of(name : String, args : Array[@help.Arg]) -> @help.Help[Page] {
  @help.Help::new("tool", text="Keeps notes.", commands=[
    Page(
      @help.CommandHelp::new(name, group="Notes", text="Keeps a note.", args~),
    ),
  ])
}

///|
/// The positional `verb` of a command with the verbs `add` and `drop`.
fn verb() -> @help.Arg {
  @help.Arg::positional("verb", help="What to do.", values=[
    ("add", "Adds a note."),
    ("drop", "Drops a note."),
  ])
}

///|
/// The faults [@help.check] finds in `manual`.
fn faults(manual : @help.Help[Page]) -> Array[String] {
  try {
    @help.check(manual)
    []
  } catch {
    @help.Faults(messages) => messages
  }
}

///|
test "an argument's default has a line in the manual unless it is empty" {
  let page = manual_of("note", [
    @help.Arg::option("limit", help="How many.", value_name="N", default="20"),
    @help.Arg::option("tag", help="Which.", value_name="TAG", default=""),
  ]).command_help("note")
  assert_true(page.contains("  - Default: `20`\n"), msg=page)
  assert_false(page.contains("  - Default: ``"), msg=page)
}

///|
test "a command with verbs is a variant holding its verbs' enum, declared beside the request" {
  let source = manual_of("note-book", [
    verb(),
    @help.Arg::option("text", help="The note.", value_name="TEXT", field=Text, verbs=[
      "add",
    ]),
  ]).request_source(rewrite="gen")
  assert_true(source.contains("\n  NoteBook(NoteBookVerb)\n"), msg=source)
  assert_true(
    source.contains(
      "pub(all) enum NoteBookVerb {\n  /// `note-book add`: Adds a note.\n  Add(text~ : String)\n  /// `note-book drop`: Drops a note.\n  Drop\n}\n",
    ),
    msg=source,
  )
}

///|
/// A request of the one command `note`, read as a generated one is.
#derive(Eq, Debug)
priv struct Note(String)

///|
impl @json.FromJson for Note with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  ignore(fields.command())
  let text : String = fields.need("text")
  fields.end()
  Note(text)
}

///|
test "a request's key that nothing read is refused by its name" {
  let note : Note = @json.from_json({ "command": "note", "text": "x" })
  assert_eq(note, Note("x"))
  try {
    let _ : Note = @json.from_json({ "command": "note", "text": "x", "tag": 1 })
    fail("accepted an unknown key")
  } catch {
    @json.JsonDecodeError((_, why)) =>
      assert_eq(why, "the request has a key it does not take: `tag`")
    e => raise e
  }
}

///|
test "two fields share a key only when no verb takes both" {
  let text = (name : String, verbs : Array[String]) => {
    @help.Arg::option(
      name,
      help="The note.",
      value_name="TEXT",
      field=Text,
      key="text",
      verbs~,
    )
  }
  let second = "`--b <TEXT>` of `tool note`: a second field `text`"
  for
    case in [
      (["add"], ["drop"], []),
      (["add"], ["add"], [second]),
      (["add"], [], [second]),
      ([], ["add"], [second]),
    ] {
    let (a, b, expected) = case
    assert_eq(
      faults(manual_of("note", [verb(), text("a", a), text("b", b)])),
      expected,
    )
  }
}

///|
test "a flag's field, and only a flag's, is a switch" {
  let wrong = (label : String) => {
    "`\{label}` of `tool note`: a flag's field, and only a flag's, is `Switch`"
  }
  let flag = (field : @help.FieldType) => {
    @help.Arg::flag("dry-run", help="Writes nothing.", field~)
  }
  let option = (field : @help.FieldType) => {
    @help.Arg::option("text", help="The note.", value_name="TEXT", field~)
  }
  assert_eq(faults(manual_of("note", [flag(Switch), option(Text)])), [])
  assert_eq(faults(manual_of("note", [flag(Text), option(Switch)])), [
    wrong("--dry-run"),
    wrong("--text <TEXT>"),
  ])
}

///|
test "each field is declared in the request by its argument's type" {
  let option = (name : String, field : @help.FieldType) => {
    @help.Arg::option(name, help="It.", value_name="IT", field~)
  }
  let source = manual_of("note", [
    option("limit", Whole),
    @help.Arg::flag("dry-run", help="Writes nothing.", field=Switch),
    option("kind", Code("Kind")),
    option("since", Optional(Whole)),
    option("tags", List(Code("Tag"))),
  ]).request_source(rewrite="gen")
  assert_true(
    source.contains(
      "\n  Note(limit~ : Int32, dry_run~ : Bool, kind~ : Kind, since~ : Int32?, tags~ : Array[Tag])\n",
    ),
    msg=source,
  )
}

///|
test "a field left out is read as its default, a switch as off, an optional one as none" {
  let option = (name : String, field : @help.FieldType, default : String?) => {
    @help.Arg::option(name, help="It.", value_name="IT", field~, default?)
  }
  let source = manual_of("note", [
    option("text", Text, None),
    option("limit", Whole, Some("20")),
    option("kind", Code("Kind"), Some("plain")),
    option("since", Optional(Whole), None),
    @help.Arg::flag("dry-run", help="Writes nothing.", field=Switch),
  ]).request_source(rewrite="gen")
  assert_true(
    source.contains(
      "Note(text=fields.need(\"text\"), limit=fields.or(\"limit\", 20), kind=fields.or(\"kind\", \"plain\"), since=fields.optional(\"since\"), dry_run=fields.or(\"dry_run\", false))\n",
    ),
    msg=source,
  )
}
