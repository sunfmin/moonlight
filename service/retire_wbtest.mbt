///|
/// The agents' requests as `verdicts` answers them: each one's id, note and
/// why it stands no more, "" while it stands.
async fn requests_of(db : String) -> Array[(Int32, String, String)] {
  guard judged(db) is Receipt(body~) &&
    @json.parse(body) is Object(o) &&
    o.get("requests") is Some(Array(rows)) else {
    fail("no requests")
  }
  rows.map(row => {
    guard row is Object(r) &&
      r.get("id") is Some(Number(id, ..)) &&
      r.get("note") is Some(String(note)) &&
      r.get("superseded") is Some(String(superseded)) else {
      panic()
    }
    (id.to_int(), note, superseded)
  })
}

///|
async test "an agent withdraws its request with why: it stands superseded and its subject no longer asks the owner" {
  with_dir((dir, db) => {
    ignore(shot(db, dir, png(b'\x00')))
    ignore(
      handle(
        RequestReview(version=Some(1), project="", flow="", note="ready"),
        db~,
      ),
    )
    assert_eq(library_of(db).map(v => v.standing), [Requested("ready")])
    assert_eq(
      text(handle(Withdraw(request=1, reason="画面已改"), db~)),
      "{\"changed\":true}",
    )
    assert_eq(requests_of(db), [(1, "ready", "已撤回：画面已改")])
    assert_eq(library_of(db).map(v => v.standing), [Open])
    // Each is refused with why: no reason, a request kept nowhere, one
    // withdrawn already.
    assert_true(
      text(handle(Withdraw(request=1, reason=" "), db~)).contains("--reason"),
    )
    assert_true(
      text(handle(Withdraw(request=9, reason="x"), db~)).contains(
        "没有这个请求",
      ),
    )
    assert_true(
      text(handle(Withdraw(request=1, reason="again"), db~)).contains(
        "已撤回",
      ),
    )
    assert_eq(requests_of(db), [(1, "ready", "已撤回：画面已改")])
  })
}

///|
async test "a retired subject leaves the wall with its requests, its versions stay as history and an owner's verdict stands" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    ignore(shot(db, dir, png(b'\x00'), variant="iphone-light"))
    ignore(shot(db, dir, png(b'\x01'), variant="iphone-dark"))
    let approve = statement(db, { "decision": "approve", "version": 1 })
    ignore(decided(db, owner.sign(approve)))
    ignore(
      handle(
        RequestReview(version=Some(2), project="", flow="", note="ready"),
        db~,
      ),
    )
    let why = "Mac 窗口改为 880×560"
    assert_true(
      text(handle(Retire(versions=[1, 2], reason=" "), db~)).contains(
        "--reason",
      ),
    )
    assert_true(
      text(handle(Retire(versions=[2, 9], reason=why), db~)).contains(
        "没有这个版本",
      ),
    )
    assert_eq(
      text(handle(Retire(versions=[1, 2], reason=why), db~)),
      "{\"changed\":true}",
    )
    guard library_of(db)
      is [
        { id: 1, current: false, standing: Approved(_), .. },
        { id: 2, current: false, standing: Superseded(retired), .. },
      ] else {
      fail("a retired subject is still on the wall")
    }
    assert_eq(retired, "已退役：\{why}")
    assert_eq(requests_of(db), [(1, "ready", "已退役：\{why}")])
    // The owner's verdict is as it was.
    assert_eq(listed(db), [("approve", true, true, "")])
    // Nothing more is asked of a retired subject.
    assert_true(text(handle(version_request(2), db~)).contains(why))
    // Its pixels captured again bring it back, open: the request made
    // before its retirement stays superseded.
    ignore(shot(db, dir, png(b'\x01'), variant="iphone-dark"))
    guard library_of(db)
      is [
        { id: 1, current: false, .. },
        { id: 2, current: false, .. },
        { id: 3, current: true, standing: Open, .. },
      ] else {
      fail("a new capture of a retired subject is not current")
    }
    assert_eq(requests_of(db), [(1, "ready", "已退役：\{why}")])
  })
}
