///|
test "a target that is not an object accepts no environment" {
  assert_false(accepts(Json::null(), Json::string("device")))
  assert_false(accepts(Json::string("ios/iphone"), Json::string("device")))
}

///|
test "a simulator or a virtual machine never satisfies a target, even one that accepts it" {
  for environment in ["simulator", "virtual-machine"] {
    let target : Json = {
      "platform": "ios",
      "deviceFamily": "iphone",
      "accept": ["device", "compatibility", environment],
    }
    let runtime : Json = {
      "platform": "ios",
      "deviceFamily": "iphone",
      "environment": environment,
    }
    assert_false(satisfies(runtime, target), msg=environment)
  }
}
