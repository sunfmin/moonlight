///|
/// The frozen frame of `Home` of Sky, `bytes` as an iPhone's capture shows
/// it, as the live route hands it on: `version` the live capture already
/// made of it, 0 for none.
fn frozen_home(bytes : Bytes, version~ : Int32 = 0) -> @core.Frozen {
  guard profile_capture(bytes) is Object(c) && c.get("state") is Some(state) else {
    panic()
  }
  {
    project: "Sky",
    origin: "",
    root: "",
    screen: "Home",
    png: bytes,
    state: state.stringify(),
    digest: "",
    latest: "null",
    version,
  }
}

///|
/// The receipt of copying a context of `marks` on `f`, with no controls.
async fn copied(db : String, f : @core.Frozen, marks : Json) -> Json {
  let answer = handle(
    Context(frame=f, marks=marks.stringify(), session="{}"),
    db~,
  )
  guard answer is Receipt(body~) else { fail(text(answer)) }
  @json.parse(body)
}

///|
/// The number `key` of a receipt.
fn field(json : Json, key : String) -> Int32 raise {
  guard json is Object(o) && o.get(key) is Some(Number(n, ..)) else {
    fail("no \{key} in \{json.stringify()}")
  }
  n.to_int()
}

///|
/// Each version of the library: (id, eligibility, current, standing).
async fn standings(db : String) -> Array[(Int32, String, Bool, String)] {
  guard handle(Feedback, db~) is Receipt(body~) &&
    @json.parse(body) is Object(o) &&
    o.get("versions") is Some(rows) else {
    fail("no library")
  }
  let versions : Array[@review.Version] = @json.from_json(rows)
  let all = versions.map(v => {
    (
      v.id,
      v.eligibility,
      v.current,
      match v.standing {
        Approved(_) => "approved"
        Open => "open"
        Superseded(_) => "superseded"
        _ => "other"
      },
    )
  })
  all.sort()
  all
}

///|
async test "a live capture for feedback or context is history and leaves the screen's approval standing" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    let approved = field(shot(db, dir, png(b'\x00')), "id")
    let approve = statement(db, { "decision": "approve", "version": approved })
    assert_eq(text(decided(db, owner.sign(approve))), "{\"changed\":true}")
    // Other pixels of the same screen, from the same iPhone, captured live
    // for a context and then for feedback: one version, history.
    let context = copied(db, frozen_home(png(b'\x01')), [
      { "x": 0.1, "y": 0.2, "width": 0.3, "height": 0.1 },
    ])
    let live = field(context, "version")
    let answer = handle(
      Annotate(
        frame=frozen_home(png(b'\x01'), version=live),
        notes=([{ "x": 0.5, "y": 0.5, "text": "Lift", "token": "n1" }] : Json).stringify(),
      ),
      db~,
    )
    guard answer is Receipt(body~) else { fail(text(answer)) }
    assert_eq(field(@json.parse(body), "version"), live)
    assert_eq(listed(db), [("approve", true, true, "")])
    assert_eq(standings(db), [
      (approved, "", true, "approved"),
      (live, @review.live_capture, false, "open"),
    ])
    // It takes no request and no verdict.
    assert_true(
      text(handle(version_request(live), db~)).contains("只作历史"),
    )
    assert_true(
      text(proposed(db, { "decision": "approve", "version": live })).contains(
        "只作历史",
      ),
    )
    // The approved pixels ingested again are still the approved version.
    assert_eq(field(shot(db, dir, png(b'\x00')), "id"), approved)
    assert_eq(listed(db), [("approve", true, true, "")])
    // The same live pixels filed afresh, naming no version, are the live
    // capture again, though the screen has an ingested version besides.
    let again = copied(db, frozen_home(png(b'\x01')), [{ "x": 0.5, "y": 0.5 }])
    assert_eq(field(again, "version"), live)
  })
}

///|
/// `moonlight discuss` with its options, each "" for none.
async fn wrote(
  db : String,
  id : Int32,
  kind : String,
  words : String,
  commit~ : String = "",
  after~ : String = "",
  proposal~ : String = "",
  session~ : String = "",
) -> @core.Answer {
  handle(
    Discuss(
      id=id.to_string(),
      kind~,
      text=words,
      agent="claude-code",
      session~,
      commit~,
      after~,
      proposal~,
    ),
    db~,
  )
}

///|
async test "an agent records proposals, decisions, changes and a summary, in order, and a change carries its commit" {
  with_dir((dir, db) => {
    let before = field(
      copied(db, frozen_home(png(b'\x00')), [{ "x": 0.5, "y": 0.5 }]),
      "version",
    )
    let d = 1
    let after = field(shot(db, dir, png(b'\x01')), "id")
    let entry = (answer : @core.Answer) => {
      guard answer is Receipt(body~) else { fail(text(answer)) }
      field(@json.parse(body), "entry")
    }
    let a = entry(wrote(db, d, "proposal", "Lift the title 8 points"))
    let b = entry(wrote(db, d, "proposal", "Shrink the header"))
    let chose = wrote(
      db,
      d,
      "decision",
      "Lift it: the owner wants the header kept",
      proposal=a.to_string(),
      session="/tmp/session.jsonl",
    )
    ignore(entry(chose))
    // A change without its commit, a decision naming no proposal of this
    // discussion and an unknown kind are refused, and keep nothing.
    for
      refused in [
        wrote(db, d, "change", "Lifted"),
        wrote(db, d, "decision", "x", proposal="99"),
        wrote(db, d, "feedback", "x"),
        wrote(db, 9, "summary", "x"),
      ] {
      assert_true(refused is Refused(..), msg=text(refused))
    }
    ignore(
      entry(
        wrote(
          db,
          d,
          "change",
          "Lifted the title",
          commit="abc123",
          after=after.to_string(),
        ),
      ),
    )
    ignore(
      entry(wrote(db, d, "summary", "Done: the title sits 8 points higher")),
    )
    guard handle(Discussion(id="1"), db~) is Receipt(body~) &&
      @json.parse(body) is Object(o) &&
      o.get("discussion") is Some(discussion) else {
      fail("no discussion")
    }
    let read : @review.Discussion = @json.from_json(discussion)
    assert_eq(read.version, before)
    assert_eq(
      read.entries.map(e => {
        (e.kind, e.agent, e.proposal, e.commit, e.after, e.session)
      }),
      [
        ("proposal", "claude-code", 0, "", 0, ""),
        ("proposal", "claude-code", 0, "", 0, ""),
        ("decision", "claude-code", a, "", 0, "/tmp/session.jsonl"),
        ("change", "claude-code", 0, "abc123", after, ""),
        ("summary", "claude-code", 0, "", 0, ""),
      ],
    )
    assert_true(read.entries.iter().all(e => e.at != ""))
    assert_true(b > a)
    // `feedback` answers the same discussion under its version.
    guard handle(Feedback, db~) is Receipt(body~) &&
      @json.parse(body) is Object(o) &&
      o.get("versions") is Some(rows) else {
      fail("no library")
    }
    let versions : Array[@review.Version] = @json.from_json(rows)
    guard versions.iter().find_first(v => v.id == before) is Some(v) else {
      fail("no version")
    }
    assert_true(v.discussions == [read])
  })
}

///|
async test "a discussion forwarded becomes one local note and its entry points at it" {
  with_dir((_, db) => {
    ignore(
      copied(db, frozen_home(png(b'\x00')), [
        { "x": 0.1, "y": 0.2, "width": 0.3, "height": 0.1, "text": "Title" },
        { "x": 0.6, "y": 0.6 },
      ]),
    )
    let forwarded = () => {
      guard handle(Forward(id="1", text="Lift the title", plan=false), db~)
        is Receipt(body~) else {
        fail("not forwarded")
      }
      @json.parse(body)
    }
    let first = forwarded()
    assert_eq(field(first, "annotation"), 1)
    assert_eq(field(forwarded(), "annotation"), 1)
    let store = @db.open(db, migrations=@core.migrations)
    defer store.close()
    let (notes, entries) = store.read(tx => {
      (
        tx
        .query("SELECT x,y,width,height,body FROM annotations", [])
        .map(r => {
          "\{r.double(0)},\{r.double(1)} \{r.double(2)}×\{r.double(3)} \{r.text(4)}"
        }),
        tx
        .query("SELECT kind,annotation,agent FROM entries", [])
        .map(r => "\{r.text(0)} \{r.int(1)} \{r.text(2)}"),
      )
    })
    // The box around both marks.
    assert_eq(notes.length(), 1)
    assert_true(
      notes[0].has_prefix("0.1,0.2 \{0.6 - 0.1}×\{0.6 - 0.2}") &&
      notes[0].contains("Lift the title") &&
      notes[0].contains("moonlight discussion 1"),
      msg=notes[0],
    )
    let forward = @core.Request::Forward(id="1", text="Again", plan=true)
    guard handle(forward, db~) is Plan(text~) else { fail("no plan") }
    assert_true(text.has_prefix("=== moonlight-1\nkind: review\n\n"))
    assert_true(text.contains("moonlight handle 1 OUTCOME"))
    ignore(handle(Handle(id="1", response="done", dry_run=false), db~))
    assert_eq(handle(forward, db~), Plan(text=""))
    assert_eq(entries, ["feedback 1 moonlight"])
  })
}

///|
async test "image writes a version's picture with each box and point drawn and numbered, the pixels elsewhere unchanged" {
  with_dir((dir, db) => {
    // A 40×20 picture in one grey.
    let canvas = {
      width: 40,
      height: 20,
      pixels: FixedArray::make(40 * 20 * 4, b'\x80'),
    }
    let grey = canvas.png()
    let path = dir + "/grey.png"
    @fs.write_binary(path, grey)
    guard handle(
        Ingest(
          project="Sky",
          shots=["Grey=" + path],
          dry_run=false,
          scenario="",
          variant="",
        ),
        db~,
      )
      is Receipt(body~) &&
      @json.parse(body) is Object(o) &&
      o.get("versions") is Some(Array([version])) else {
      fail("not ingested")
    }
    let id = field(version, "id").to_string()
    let out = dir + "/out.png"
    let wrote = (marks : FixedArray[String]) => {
      handle(Picture(version=id, out~, marks~), db~)
    }
    // None drawn: the original bytes.
    assert_true(wrote([]) is Receipt(..))
    assert_eq(@fs.read_binary(out), grey)
    assert_true(wrote(["0.25,0.25,0.5,0.5", "0.9,0.5"]) is Receipt(..))
    guard Canvas::of(@fs.read_binary(out)) is Some(drawn) else {
      fail("no PNG")
    }
    let at = (x : Int32, y : Int32) => {
      let i = (y * 40 + x) * 4
      (drawn.pixels[i], drawn.pixels[i + 1], drawn.pixels[i + 2])
    }
    // The box's frame is red; far from both marks, the grey is unchanged.
    assert_eq(at(29, 10), (b'\xcc', b'\x48', b'\x1d'))
    assert_eq(at(2, 18), (b'\x80', b'\x80', b'\x80'))
    assert_eq(at(20, 10), (b'\x80', b'\x80', b'\x80'))
    // A mark off the picture, or a box with no size, is refused.
    assert_true(wrote(["0.9,0.9,0.5,0.5"]) is Refused(..))
    assert_true(wrote(["0.1,0.1,0,0"]) is Refused(..))
    assert_true(
      handle(Picture(version="99", out~, marks=[]), db~) is Refused(..),
    )
  })
}

///|
async test "a discussion whose marks lie on one line forwards a point, never a box of no height" {
  with_dir((_, db) => {
    ignore(
      copied(db, frozen_home(png(b'\x00')), [
        { "x": 0.2, "y": 0.5 },
        { "x": 0.6, "y": 0.5 },
      ]),
    )
    guard handle(Forward(id="1", text="Align these", plan=false), db~)
      is Receipt(_) else {
      fail("not forwarded")
    }
    let store = @db.open(db, migrations=@core.migrations)
    defer store.close()
    let notes = store.read(tx => {
      tx
      .query("SELECT x,y,width,height FROM annotations", [])
      .map(r => (r.double(0), r.double(1), r.double(2), r.double(3)))
    })
    assert_eq(notes, [(0.2, 0.5, 0.0, 0.0)])
  })
}
