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

///|
test "a variant's label holds its textCategory and its id, so each text size reads apart, and is as before without them" {
  let label = (id : String, size : String) => {
    let variant : Map[String, Json] = {
      "locale": "es",
      "width": 393,
      "height": 852,
      "appearance": "light",
    }
    if id != "" {
      variant["id"] = Json::string(id)
    }
    if size != "" {
      variant["textCategory"] = Json::string(size)
    }
    variant_label(Json::object(variant))
  }
  assert_eq(
    label("iphone-6.3-light-es-accessibility3", ""),
    "es light 393×852 · iphone-6.3-light-es-accessibility3",
  )
  assert_eq(
    label("iphone-6.3-light-es-large", ""),
    "es light 393×852 · iphone-6.3-light-es-large",
  )
  assert_eq(label("", ""), "es light 393×852")
  assert_eq(label("", "accessibility3"), "es light 393×852 accessibility3")
  assert_eq(label("", "large"), "es light 393×852 large")
  assert_eq(
    label("iphone-6.3-es", "accessibility3"),
    "es light 393×852 accessibility3 · iphone-6.3-es",
  )
}
