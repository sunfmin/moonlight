///|
/// A PNG `width` by `height`, its pixels a gradient, so it is no flat
/// colour a thumbnail could keep by chance.
fn wide(width : Int32, height : Int32) -> Bytes {
  let pixels = FixedArray::make(width * height * 4, b'\xff')
  for y in 0..<height {
    for x in 0..<width {
      let at = (y * width + x) * 4
      pixels[at] = (x % 256).to_byte()
      pixels[at + 1] = (y % 256).to_byte()
    }
  }
  ({ width, height, pixels, } : Canvas).png()
}

///|
/// Ingests `bytes` as screen `screen` of project `project`, a PNG with no
/// provenance, and answers its version's ID and digest.
async fn ingested(
  db : String,
  dir : String,
  project : String,
  screen : String,
  bytes : Bytes,
) -> (Int32, String) {
  let file = "\{dir}/\{screen}.png"
  @fs.write_binary(file, bytes)
  guard handle(
      Ingest(
        project~,
        shots=["\{screen}=\{file}"],
        dry_run=false,
        scenario="",
        variant="",
      ),
      db~,
    )
    is Receipt(body~) &&
    @json.parse(body) is Object(o) &&
    o.get("versions") is Some(Array([Object(v)])) &&
    v.get("id") is Some(Number(id, ..)) &&
    v.get("digest") is Some(String(digest)) else {
    fail("ingest failed")
  }
  (id.to_int(), digest)
}

///|
/// The code of the first fault `answer` refuses with, "" for an answer.
fn refusal(answer : @core.Answer) -> String {
  match answer {
    Refused(faults~, ..) if faults.length() > 0 =>
      @help.Table::code(faults[0].code)
    _ => ""
  }
}

///|
async test "ingest keeps each original and a 480 px thumbnail as files beside the store, none in SQLite" {
  with_dir((dir, db) => {
    let bytes = wide(1200, 600)
    let (_, digest) = ingested(db, dir, "Sky", "Lake", bytes)
    let original = "\{dir}/images/\{digest[:2]}/\{digest}.png"
    let thumbnail = "\{dir}/thumbs/\{digest[:2]}/\{digest}.w480.png"
    assert_eq(@fs.read_binary(original), bytes)
    guard Canvas::of(@fs.read_binary(thumbnail)) is Some(small) else {
      fail("the thumbnail is no PNG")
    }
    assert_eq((small.width, small.height), (480, 240))
    // Each thumbnail pixel is the mean of the source pixels under it, to
    // the right edge: opaque, its green the row's.
    let last = (100 * 480 + 479) * 4
    assert_eq(
      (small.pixels[last + 1], small.pixels[last + 3]),
      (b'\xfa', b'\xff'),
    )
    // The store keeps no image: no table of them is left.
    let store = @db.open(db, migrations=@core.migrations)
    let tables = store.read(tx => {
      tx.query("SELECT count(*) FROM sqlite_master WHERE name='images'", [])[0].int(
        0,
      )
    })
    store.close()
    assert_eq(tables, 0)
    // Each is served as it is kept.
    guard handle(Image(digest~, thumbnail=false), db~) is Image(png~) else {
      fail("no original")
    }
    assert_eq(png, bytes)
    guard handle(Image(digest~, thumbnail=true), db~) is Image(png~) else {
      fail("no thumbnail")
    }
    assert_eq(png, @fs.read_binary(thumbnail))
    // The same bytes again reuse the file as it is, never written over; a
    // dry run writes none.
    @fs.rename(original, dir + "/kept.png")
    @fs.symlink(target=dir + "/kept.png", original)
    @fs.rename(thumbnail, dir + "/small.png")
    @fs.symlink(target=dir + "/small.png", thumbnail)
    ingested(db, dir, "Sky", "Lake", bytes) |> ignore
    assert_true(@fs.kind(original, follow_symlink=false) is SymLink)
    assert_true(@fs.kind(thumbnail, follow_symlink=false) is SymLink)
    @fs.remove(dir + "/images", recursive=true)
    @fs.write_binary(dir + "/dry.png", wide(600, 10))
    handle(
      Ingest(
        project="Sky",
        shots=["Dry=" + dir + "/dry.png"],
        dry_run=true,
        scenario="",
        variant="",
      ),
      db~,
    )
    |> ignore
    assert_false(@fs.exists(dir + "/images"))
  })
}

///|
async test "an original whose bytes changed or went missing is refused naming its version and file, never served, drawn or signed over" {
  with_dir((dir, db) => {
    let bytes = wide(600, 300)
    let (id, digest) = ingested(db, dir, "Sky", "Lake", bytes)
    let original = "\{dir}/images/\{digest[:2]}/\{digest}.png"
    @fs.write_binary(original, wide(600, 301), create_mode=CreateOrTruncate)
    let served = handle(Image(digest~, thumbnail=false), db~)
    assert_eq(refusal(served), "bad_image")
    let message = text(served)
    assert_true(
      message.contains("version \{id} (Sky / Lake v1)") &&
      message.contains(original),
      msg=message,
    )
    let out = dir + "/out.png"
    let drawn = handle(Picture(version=id.to_string(), out~, marks=[]), db~)
    assert_eq(refusal(drawn), "bad_image")
    assert_false(@fs.exists(out))
    // A verdict is never proposed over a changed picture of a version that
    // stands for its target.
    guard shot(db, dir, png(b'\x00')) is Object(eligible) &&
      eligible.get("id") is Some(Number(eligible_id, ..)) &&
      eligible.get("digest") is Some(String(signed)) else {
      fail("no eligible version")
    }
    @fs.write_binary(
      "\{dir}/images/\{signed[:2]}/\{signed}.png",
      png(b'\x01'),
      create_mode=CreateOrTruncate,
    )
    assert_eq(
      refusal(proposed(db, { "decision": "approve", "version": eligible_id })),
      "bad_image",
    )
    // The preview kept is still a preview: it is not verified.
    guard handle(Image(digest~, thumbnail=true), db~) is Image(_) else {
      fail("no thumbnail")
    }
    @fs.remove(original)
    assert_eq(
      refusal(handle(Image(digest~, thumbnail=false), db~)),
      "bad_image",
    )
    // A digest no version has is unknown, and no path is made of another.
    assert_eq(
      refusal(handle(Image(digest="../review", thumbnail=false), db~)),
      "usage",
    )
  })
}

///|
async test "a deleted thumbnail is made again from its original on its first request" {
  with_dir((dir, db) => {
    let (_, digest) = ingested(db, dir, "Sky", "Lake", wide(960, 200))
    let kept = @fs.read_binary("\{dir}/thumbs/\{digest[:2]}/\{digest}.w480.png")
    @fs.remove(dir + "/thumbs", recursive=true)
    guard handle(Image(digest~, thumbnail=true), db~) is Image(png~) else {
      fail("no thumbnail")
    }
    assert_eq(png, kept)
    assert_eq(
      @fs.read_binary("\{dir}/thumbs/\{digest[:2]}/\{digest}.w480.png"),
      kept,
    )
  })
}

///|
async test "a store that still keeps images in SQLite is refused store_has_images and left as it was" {
  with_dir((_, db) => {
    let old = @core.migrations[:8].to_owned()
    let store = @db.open(db, migrations=old)
    store.write(dry_run=false, tx => {
      tx.execute("INSERT INTO images VALUES('d',x'00')", [])
    })
    |> ignore
    store.close()
    let answer = handle(Feedback, db~)
    assert_eq(refusal(answer), "store_has_images")
    assert_eq(answer.exit_code().get(), 8)
    let store = @db.open(db, migrations=old)
    let left = store.read(tx => {
      (
        tx.query("PRAGMA user_version", [])[0].int(0),
        tx.query("SELECT count(*) FROM images", [])[0].int(0),
      )
    })
    store.close()
    assert_eq(left, (8, 1))
  })
}

///|
async test "the studio's library reads the projects with one cover each, and a project's versions only when it is opened" {
  with_dir((dir, db) => {
    let (lake, _) = ingested(db, dir, "Sky", "Lake", png(b'\x00'))
    let (map, _) = ingested(db, dir, "Atlas", "Map", png(b'\x01'))
    let (list, _) = ingested(db, dir, "Atlas", "List", wide(600, 10))
    let read = (project : String, version : Int32) => {
      guard handle(Library(project~, version~), db~) is Receipt(body~) &&
        @json.parse(body) is Object(o) else {
        fail("no library")
      }
      o
    }
    let ids = (o : Map[String, Json]) => {
      guard o.get("versions") is Some(Array(rows)) else { fail("no versions") }
      rows.map(r => {
        guard r is Object(v) && v.get("id") is Some(Number(id, ..)) else {
          fail("no id")
        }
        id.to_int()
      })
    }
    let overview = read("", 0)
    assert_eq(ids(overview), [list, lake])
    guard overview.get("projects") is Some(Array([Object(atlas), Object(sky)])) else {
      fail("no projects")
    }
    assert_eq(atlas.get("project"), Some("Atlas"))
    assert_eq(atlas.get("cover"), Some(Json::number(list.to_double())))
    assert_eq(atlas.get("versions"), Some(Json::number(2.0)))
    assert_eq(atlas.get("batch"), Some(Json::number(1.0)))
    assert_eq(sky.get("project"), Some("Sky"))
    assert_eq(ids(read("Atlas", 0)), [list, map])
    assert_eq(ids(read("", map)), [list, map])
    assert_eq(ids(read("", 99)), [])
    // `moonlight feedback` still answers every version.
    guard handle(Feedback, db~) is Receipt(body~) &&
      @json.parse(body) is Object(every) else {
      fail("no feedback")
    }
    assert_eq(ids(every), [list, map, lake])
  })
}

///|
async test "an older version with a note stays in the overview, and its note's words are read without its picture" {
  with_dir((dir, db) => {
    guard shot(db, dir, png(b'\x00')) is Object(home) &&
      home.get("id") is Some(Number(id, ..)) &&
      home.get("digest") is Some(String(digest)) else {
      fail("no version")
    }
    guard handle(
        Annotate(
          frame=frozen_home(png(b'\x00'), version=id.to_int()),
          notes=([{ "x": 0.5, "y": 0.5, "text": "Lift", "token": "n1" }] : Json).stringify(),
        ),
        db~,
      )
      is Receipt(body~) else {
      fail("not annotated")
    }
    let noted = field(@json.parse(body), "version")
    // A later submission's version is the project's cover; the noted one,
    // neither cover nor favourite nor discussed, is listed for its note.
    let (lake, _) = ingested(db, dir, "Sky", "Lake", png(b'\x01'))
    guard handle(Library(project="", version=0), db~) is Receipt(body~) &&
      @json.parse(body) is Object(o) &&
      o.get("versions") is Some(Array(rows)) else {
      fail("no library")
    }
    let ids = rows.map(r => {
      guard r is Object(v) && v.get("id") is Some(Number(id, ..)) else {
        fail("no id")
      }
      id.to_int()
    })
    assert_eq(ids, [lake, noted])
    // The words alone read no picture: a missing original refuses nothing.
    @fs.remove("\{dir}/images/\{digest[:2]}/\{digest}.png")
    let answer = handle(Annotation(id="1", png="", marked=""), db~)
    guard answer is Receipt(body~) else { fail(text(answer)) }
    assert_true(body.contains("\"text\":\"Lift\""), msg=body)
  })
}

///|
async test "an annotation's original and marked picture are written to new files only, a file already there refused and left as it was" {
  with_dir((dir, db) => {
    let original = wide(60, 40)
    let notes : Json = [{ "x": 0.5, "y": 0.5, "text": "Lift", "token": "n1" }]
    guard handle(
        Annotate(frame=frozen_home(original), notes=notes.stringify()),
        db~,
      )
      is Receipt(_) else {
      fail("not annotated")
    }
    let (png, marked) = (dir + "/original.png", dir + "/marked.png")
    let asked = (png : String, marked : String) => {
      text(handle(Annotation(id="1", png~, marked~), db~))
    }
    let answer = asked(png, marked)
    assert_true(answer.contains("\"text\":\"Lift\""), msg=answer)
    assert_eq(@fs.read_binary(png), original)
    let drawn = @fs.read_binary(marked)
    assert_true(drawn != original && Canvas::of(drawn) is Some(_))
    let mine = dir + "/mine.png"
    @fs.write_binary(mine, b"mine")
    let refused = asked(mine, "")
    assert_true(refused.contains("supply a new writable PNG path"), msg=refused)
    let refused = asked("", mine)
    assert_true(refused.contains("PNG path for --marked"), msg=refused)
    assert_eq(@fs.read_binary(mine), b"mine")
  })
}
