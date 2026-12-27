///|
/// The library's versions as the browser reads them.
async fn library_of(db : String) -> Array[@review.Version] {
  guard handle(Feedback, db~) is Receipt(body~) &&
    @json.parse(body) is Object(o) &&
    o.get("versions") is Some(rows) else {
    fail("no library")
  }
  let versions : Array[@review.Version] = @json.from_json(rows)
  versions.sort_by_key(v => v.id)
  versions
}

///|
/// The flows `flows` lists, each with where it stands.
async fn flows_standing(db : String) -> Array[@review.Flow] {
  guard flows_of(db) is Object(o) && o.get("flows") is Some(rows) else {
    fail("no flows")
  }
  @json.from_json(rows)
}

///|
async test "the version on the wall is the one propose and verdicts cover, and the library says where it stands" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    // One subject: two iPhone captures, then a Mac capture of it, which is
    // history only, though it is the latest.
    ignore(shot(db, dir, png(b'\x00')))
    ignore(shot(db, dir, png(b'\x01')))
    ignore(
      shot(
        db,
        dir,
        png(b'\x00'),
        capture=profile_capture(png(b'\x00'), host="macos/mac/device"),
      ),
    )
    let versions = library_of(db)
    assert_eq(versions.map(v => (v.id, v.eligibility, v.current)), [
      (1, "", false),
      (2, "", true),
      (3, "target-mismatch", false),
    ])
    let wall = versions.filter(v => v.current)
    guard wall is [shown] else { fail("not one version on the wall") }
    let approve = statement(db, { "decision": "approve", "version": shown.id })
    assert_true(approve.contains("\"version\":\{shown.id}"), msg=approve)
    assert_true(
      text(proposed(db, { "decision": "approve", "version": 3 })).contains(
        "不能用于认可",
      ),
    )
    assert_eq(
      text(
        handle(
          RequestReview(
            version=Some(shown.id),
            project="",
            flow="",
            note="ready",
          ),
          db~,
        ),
      ),
      "{\"changed\":true}",
    )
    // A request is about the subject, whichever of its versions shows it.
    assert_eq(library_of(db).map(v => v.standing), [
      Requested("ready"),
      Requested("ready"),
      Requested("ready"),
    ])
    assert_eq(text(decided(db, owner.sign(approve))), "{\"changed\":true}")
    guard judged(db) is Receipt(body~) &&
      @json.parse(body) is Object(o) &&
      o.get("verdicts") is Some(Array([Object(verdict)])) &&
      verdict.get("covers") is Some(Object(covers)) else {
      fail("no verdict")
    }
    assert_eq(covers.get("version"), Some(Json::number(shown.id.to_double())))
    assert_eq(verdict.get("current"), Some(Json::boolean(true)))
    // Approved as shown; the older version, and the Mac's, are left to
    // their requests.
    guard library_of(db).map(v => v.standing) is [Open, Approved(_), Open] else {
      fail("the approval is not on the version it covers")
    }
    // A new iPhone capture is current: the approval is reopened, with why.
    ignore(shot(db, dir, png(b'\x00')))
    guard library_of(db) is [.., { id: 4, current: true, standing, .. }] else {
      fail("the new capture is not current")
    }
    assert_eq(standing, Reopened("新版本 r4 取代了认可的 r2"))
  })
}

///|
async test "a signature that does not verify approves nothing, and a request stands only on its own subject" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    ignore(shot(db, dir, png(b'\x00')))
    ignore(shot(db, dir, png(b'\x00'), variant="iphone-dark"))
    let approve = statement(db, { "decision": "approve", "version": 1 })
    let signed = owner.sign(approve)
    // The verdict as kept, with a signature over other bytes.
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      tx.execute(
        "INSERT INTO verdicts(subject,statement,credential,authenticator,client,signature) VALUES(?,?,?,?,?,?)",
        [
          Text(
            @review.visual_subject(
              project="Sky",
              screen="Home",
              scenario="moonlight.conformance",
              variant="",
              target="ios/iphone",
            ).stringify(),
          ),
          Text(approve),
          Text(owner.credential),
          Blob(bytes_of(signed, "authenticator")),
          Blob(bytes_of(signed, "client")),
          Blob(b"forged"),
        ],
      )
    })
    |> ignore
    store.close()
    assert_eq(listed(db), [("approve", false, true, "")])
    assert_eq(
      text(
        handle(
          RequestReview(version=Some(2), project="", flow="", note="dark"),
          db~,
        ),
      ),
      "{\"changed\":true}",
    )
    assert_eq(library_of(db).map(v => v.standing), [Open, Requested("dark")])
  })
}

///|
async test "a visual subject kept before targets stands superseded, whatever was asked of it" {
  with_dir((dir, db) => {
    ignore(shot(db, dir, png(b'\x00'), variant="iphone-light", png=true))
    ignore(shot(db, dir, png(b'\x00')))
    guard library_of(db)
      is [{ target: "", standing: Superseded(why), .. }, { standing: Open, .. }] else {
      fail("a subject with no target was not superseded")
    }
    // What request answers about it: the same reason, with what to do.
    let refused = text(handle(version_request(1), db~))
    assert_true(why != "" && refused.contains(why), msg=refused)
    assert_true(why.contains("重新截取"), msg=why)
  })
}

///|
async test "a flow the ledger binds to no target stands superseded with what to do" {
  with_dir((dir, db) => {
    let root = ledger(dir, db)
    guard flows_standing(db) is [{ standing: Open, target: "ios/iphone", .. }] else {
      fail("a bound, replayed flow was not open")
    }
    let definition = root + "/qa/flows/save/flow.json"
    @fs.write_text(
      definition,
      @fs.read_text(definition).replace(
        old=",\n \"target\": {\"platform\": \"ios\", \"deviceFamily\": \"iphone\"}",
        new="",
      ),
    )
    guard flows_standing(db) is [{ standing: Superseded(why), target: "", .. }] else {
      fail("a flow with no target was not superseded")
    }
    assert_true(why.contains("flow.json 中指定 target"), msg=why)
  })
}

///|
async test "a flow request reads the ledger once: one git rev-parse" {
  with_dir((dir, db) => {
    let root = ledger(dir, db)
    let bin = dir + "/bin"
    @fs.mkdir(bin)
    let path = @env.get_env_var("PATH").unwrap()
    // A Git call from another test can outlive this fixture. Only our
    // own ledger may write here. Let every other call use the real Git.
    @fs.write_text(
      bin + "/git",
      (
        $|#!/bin/sh
        $|if [ "$2" != \{quoted(root)} ]; then
        $|  PATH=\{quoted(path)} exec git "$@"
        $|fi
        $|echo "$*" >> \{quoted(dir + "/git.log")}
        $|echo 0123456789abcdef
      ),
      permission=0o700,
    )
    @env.set_env_var("PATH", "\{bin}:\{path}")
    defer @env.set_env_var("PATH", path)
    assert_eq(
      text(
        handle(
          RequestReview(version=None, project="Sky", flow="save", note="ready"),
          db~,
        ),
      ),
      "{\"changed\":true}",
    )
    let calls = @fs.read_text(dir + "/git.log")
      .split("\n")
      .filter(line => line.contains("-C \{root} rev-parse"))
      .count()
    assert_eq(calls, 1)
  })
}

///|
async test "captures of one scene at two text sizes, told apart only by the variant's id or only by its textCategory, are two subjects" {
  for field in ["id", "textCategory"] {
    with_dir((dir, db) => {
      for size in ["large", "accessibility3"] {
        let variant : Map[String, Json] = {
          "locale": "es",
          "width": 393,
          "height": 852,
          "appearance": "light",
        }
        variant[field] = Json::string(size)
        let capture = profile_capture(
          png(b'\x00'),
          variant=Json::object(variant),
        )
        ignore(shot(db, dir, png(b'\x00'), capture~))
      }
      // Each is its own subject's first version, and current.
      guard library_of(db)
        is [
          { revision: 1, current: true, variant: a, .. },
          { revision: 1, current: true, variant: b, .. },
        ] else {
        fail("two text sizes by \{field} are versions of one subject")
      }
      assert_true(a != b, msg=a)
    })
  }
}
