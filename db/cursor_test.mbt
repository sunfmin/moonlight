///|
async test "changes resume after a multi-digit cursor without replaying earlier writes" {
  with_store((store, _) => {
    for i in 0..<10 {
      ignore(set(store, i.to_string(), "x"))
    }
    let cursor = store.read(tx => tx.cursor())
    ignore(set(store, "next", "x"))
    assert_eq(ids(store.changes(Some(cursor)).0), ["next"])
  })
}
