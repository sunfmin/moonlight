///|
/// `value` written as JSON, then read back.
fn[T : ToJson + @json.FromJson] round_trip(value : T) -> T raise {
  @json.from_json(@json.parse(ToJson::to_json(value).stringify()))
}

///|
test "a request is its command under `command`" {
  let doctor = @core.Request::Doctor
  assert_eq(ToJson::to_json(doctor).stringify(), "{\"command\":\"doctor\"}")
  assert_eq(round_trip(doctor), doctor)
}

///|
test "an answer is its fields alone, and reads back" {
  let found = @core.Answer::Doctor(findings=[{ finding: "f", fix: "x", }])
  assert_eq(
    ToJson::to_json(found).stringify(),
    "{\"findings\":[{\"finding\":\"f\",\"fix\":\"x\"}]}",
  )
  assert_eq(round_trip(found), found)
  let refused = @core.Answer::usage("no command `x`")
  assert_eq(
    ToJson::to_json(refused).stringify(),
    "{\"error\":\"no command `x`\",\"faults\":[{\"code\":\"usage\",\"message\":\"no command `x`\",\"fix\":\"run `moonlight --help`, then the command with what it takes\"}]}",
  )
  assert_eq(round_trip(refused), refused)
}

///|
test "a refusal exits with its code, an answer 0" {
  assert_eq(@core.Answer::usage("x").exit_code().get(), 2)
  assert_eq(@core.Answer::Doctor(findings=[]).exit_code().get(), 0)
}

///|
test "each refusal exits with a code of its own, never an answer's 0" {
  let by_code : Map[Int32, @core.Refusal] = Map([(0, Usage)])
  for refusal in @core.Refusal::all() {
    let code = refusal.exit_code().get()
    assert_false(by_code.contains(code), msg="\{code} is another's too")
    by_code[code] = refusal
  }
}

///|
/// A variant with an optional field, its JSON written as `Request` and
/// `Answer` write theirs: by `@core.optional_json` and
/// `@core.optional_from`.
#derive(Eq, Debug)
enum Shape {
  Add(text~ : String, id~ : Int32?)
}

///|
impl ToJson for Shape with fn to_json(self) {
  match self {
    Add(text~, id~) =>
      { "text": ToJson::to_json(text), "id": @core.optional_json(id) }
  }
}

///|
impl @json.FromJson for Shape with fn from_json(json, path) {
  guard json is Object(object) && object.get("text") is Some(String(text)) else {
    raise path.error("an add is `{\"text\", \"id\"}`")
  }
  Add(text~, id=@core.optional_from(object.get("id"), path))
}

///|
test "an optional field is its value or null, never MoonBit's array" {
  let set = Shape::Add(text="t", id=Some(4))
  assert_eq(ToJson::to_json(set).stringify(), "{\"text\":\"t\",\"id\":4}")
  assert_eq(round_trip(set), set)
  let unset = Shape::Add(text="t", id=None)
  assert_eq(ToJson::to_json(unset).stringify(), "{\"text\":\"t\",\"id\":null}")
  assert_eq(round_trip(unset), unset)
}

///|
test "the store's requests and answers read back" {
  for
    request in [
      @core.Request::Changes(since=Some("3")),
      Changes(since=None),
      Db(Export),
    ] {
    assert_eq(round_trip(request), request)
  }
  assert_eq(
    ToJson::to_json(@core.Request::Db(Export)).stringify(),
    "{\"command\":\"db\",\"verb\":\"export\"}",
  )
  let changes = @core.Answer::Changes(
    changes=["{\"cursor\":\"1\"}"],
    cursor="1",
  )
  assert_eq(
    ToJson::to_json(changes).stringify(),
    "{\"changes\":[{\"cursor\":\"1\"}],\"cursor\":\"1\"}",
  )
  assert_eq(round_trip(changes), changes)
  let exported = @core.Answer::Exported(store="{\"version\":0,\"tables\":{}}")
  assert_eq(round_trip(exported), exported)
  assert_eq(exported.exit_code().get(), 0)
}

///|
test "a request leaves out only what has a default, and names a command there is" {
  let read = (json : Json) => {
    let request : Result[@core.Request, String] = Ok(@json.from_json(json)) catch {
      @json.JsonDecodeError((_, why)) => Err(why)
    }
    request
  }
  let left_out : Array[(Json, @core.Request)] = [
    (
      {
        "command": "ingest",
        "project": "Sky",
        "shots": ["Lake=lake.png"],
        "dry_run": true,
      },
      Ingest(
        project="Sky",
        shots=["Lake=lake.png"],
        dry_run=true,
        scenario="",
        variant="",
      ),
    ),
    (
      { "command": "image", "digest": "ab12" },
      Image(digest="ab12", thumbnail=false),
    ),
    (
      { "command": "library", "project": "Sky" },
      Library(project="Sky", version=0),
    ),
    ({ "command": "changes" }, Changes(since=None)),
  ]
  for case in left_out {
    assert_eq(read(case.0), Ok(case.1))
  }
  assert_eq(
    read({ "command": "forward", "id": "3" }),
    Err("the request names no `text`"),
  )
  assert_eq(read({ "command": "nosuch" }), Err("no command `nosuch`"))
  assert_eq(
    read({ "command": "db", "verb": "drop" }),
    Err("no command `db drop`"),
  )
}

///|
test "local review requests and receipts read back" {
  let requests : Array[@core.Request] = [
    Ingest(
      project="Sky",
      shots=["Lake=lake.png"],
      dry_run=true,
      scenario="",
      variant="",
    ),
    Handle(id="13", response="Fixed", dry_run=false),
    Feedback,
  ]
  for request in requests {
    assert_eq(round_trip(request), request)
  }
  let responses : Array[@core.Answer] = [
    Receipt(body="{\"versions\":[],\"cursor\":\"0\"}"),
    Receipt(body="{\"changed\":false}"),
  ]
  for answer in responses {
    assert_eq(round_trip(answer), answer)
  }
}

///|
test "every command of argv and HTTP reads back" {
  let requests : Array[@core.Request] = [
    Bind(project="Sky", checkout=Some("atlas")),
    Bind(project="Sky", checkout=None),
    Annotation(id="1", png="", marked="marked-1.png"),
    Verdicts,
    RequestReview(version=Some(3), project="", flow="", note="ready"),
    RequestReview(version=None, project="Sky", flow="login", note=""),
    Review(edit="[\"Favourite\",1,true]"),
    Flows,
    Owner,
    Enroll(registration="{}"),
    Propose(proposal="{\"decision\":\"approve\",\"version\":1}"),
    Decide(verdict="{}"),
    Pending,
    Pend(choice="{\"decision\":\"approve\",\"version\":1}"),
    Unpend(id=4),
    Image(digest="ab12", thumbnail=false),
    Image(digest="ab12", thumbnail=true),
    Library(project="", version=0),
    Library(project="Sky", version=0),
    Library(project="", version=7),
    SignInChallenge(nonce="n1"),
    SignIn(nonce="n1", assertion="{}"),
    Capture(
      project="Sky",
      screen="Lake",
      png=b"\x89PNG\x00\xff",
      state="{\"scenario\":\"a\"}",
      digest="",
      latest="null",
    ),
    Annotate(
      frame={
        project: "MoonlightConformance",
        origin: "https://github.com/sunfmin/moonlight-protocol.git",
        root: "",
        screen: "Sign in",
        png: b"\x89PNG\x00\xff",
        state: "{\"scenario\":\"a\"}",
        digest: "",
        latest: "null",
        version: 0,
      },
      notes="[{\"x\":0.1,\"y\":0.2,\"text\":\"Lift\",\"token\":\"t\"}]",
    ),
    Context(
      frame={
        project: "MoonlightConformance",
        origin: "https://github.com/sunfmin/moonlight-protocol.git",
        root: "",
        screen: "Sign in",
        png: b"\x89PNG\x00\xff",
        state: "{\"scenario\":\"a\"}",
        digest: "",
        latest: "null",
        version: 7,
      },
      marks="[]",
      session="{}",
    ),
    Picture(version="7", out="f.png", marks=["0.1,0.2,0.3,0.1", "0.5,0.5"]),
    Discussion(id="3"),
    Discuss(
      id="3",
      kind="change",
      text="Lifted the title",
      agent="claude-code",
      session="",
      commit="abc",
      after="9",
      proposal="",
    ),
    Forward(id="3", text="Lift the title"),
  ]
  for request in requests {
    assert_eq(round_trip(request), request)
  }
  assert_eq(
    ToJson::to_json(@core.Request::Bind(project="Sky", checkout=None)).stringify(),
    "{\"command\":\"bind\",\"project\":\"Sky\",\"checkout\":null}",
  )
  let image = @core.Answer::Image(png=b"\x89PNG\x00")
  assert_eq(round_trip(image), image)
  assert_eq(image.exit_code().get(), 0)
}
