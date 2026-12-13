///|
test "a visual subject kept before targets stands superseded, whatever was asked of it" {
  let legacy = visual_subject(
    project="Sky",
    screen="Lake",
    scenario="",
    variant="",
  )
  guard standing(legacy, 0, [], []) is Superseded(why) else {
    fail("a subject with no target was not superseded")
  }
  assert_eq(why, evidence_required(legacy))
  let targeted = visual_subject(
    project="Sky",
    screen="Lake",
    scenario="",
    variant="",
    target="ios/iphone",
  )
  assert_true(standing(targeted, 0, [], []) is Open)
}

///|
test "a flow subject kept before flows had targets stands superseded" {
  let legacy = flow_subject(project="Sky", flow="save")
  guard standing(legacy, 0, [], []) is Superseded(why) else {
    fail("a flow with no target was not superseded")
  }
  assert_true(why.contains("trot-cli explore --target"))
  let bound = flow_subject(project="Sky", flow="save", target="ios/iphone")
  assert_true(standing(bound, 0, [], []) is Open)
}
