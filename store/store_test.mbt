///|
test "a cursor is 1 to 18 digits: a longer number is refused, though it fits" {
  assert_eq(@store.after(Some("999999999999999999")), Ok(999999999999999999L))
  assert_eq(
    @store.after(Some("1000000000000000000")),
    Err("1000000000000000000"),
  )
  assert_eq(@store.after(Some("")), Err(""))
}
