///|
test "a session opens on the chosen row's target, opt-in and all" {
  let compatible : Json = {
    "platform": "ios",
    "deviceFamily": "ipad",
    "accept": "compatibility",
  }
  let row : @wire.Target = {
    key: "ios/ipad",
    label: "iPad",
    target: compatible,
    available: true,
    runtime: Json::null(),
    remedy: "",
  }
  let l = { ..no_live, platform: "ios/ipad", targets: [row], }
  assert_eq(start_body(l), { "target": compatible })
  // A key no row lists opens on the key's own target.
  assert_eq(start_body({ ..l, platform: "ios/iphone", }), {
    "target": { "platform": "ios", "deviceFamily": "iphone" },
  })
  // None chosen opens on whatever the provider picks.
  assert_eq(start_body({ ..l, platform: "", }), {})
}
