///|
async test "changes resume after a multi-digit cursor without replaying earlier writes" {
  with_store(notes => {
    for i in 0..<10 {
      ignore(@store.Contract::set(notes, i.to_string(), "x", false))
    }
    let cursor = @store.Contract::cursor(notes)
    ignore(@store.Contract::set(notes, "next", "x", false))
    guard @store.Contract::changes(notes, Some(cursor)).0 is [Object(change)] else {
      fail("not one change")
    }
    assert_eq(change.get("id"), Some("next"))
  })
}
