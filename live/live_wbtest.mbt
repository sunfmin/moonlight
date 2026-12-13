///|
test "only a provider on loopback is accepted and at its port alone" {
  for url in ["http://127.0.0.1:4723", "http://localhost:4723/"] {
    assert_eq(Provider::new(url).base, "http://127.0.0.1:4723")
  }
  for
    url in [
      "http://example.com:4723", "http://127.0.0.1.example.com:1", "http://127.0.0.1:4723/session",
      "https://127.0.0.1:4723", "http://127.0.0.1:", "http://0.0.0.0:4723",
    ] {
    assert_true(
      try {
        ignore(Provider::new(url))
        false
      } catch {
        _ => true
      },
      msg=url,
    )
  }
}

///|
test "a recording keeps no text typed into a secure control" {
  let control = (id : String, traits : Array[Json], value : String) => {
    let json : Json = {
      "element": "e-\{id}",
      "semanticId": id,
      "traits": Json::array(traits),
      "value": value,
    }
    json
  }
  let before : Json = {
    "controls": [
      control("secret", ["textField", "secure"], ""),
      control("name", ["textField"], ""),
    ],
  }
  let after : Json = {
    "state": { "frame": 2 },
    "controls": [
      control("secret", ["textField", "secure", "focused"], ""),
      control("name", ["textField"], ""),
    ],
  }
  guard before is Object(b) &&
    b.get("controls") is Some(Array([Object(secret), Object(name)])) else {
    fail("fixture")
  }
  let typed = record("type", "secret", "hunter2", secret, before, after)
  assert_false(typed.stringify().contains("hunter2"))
  assert_eq(
    typed.stringify(),
    "{\"state\":{\"frame\":2},\"action\":{\"kind\":\"type\",\"semanticId\":\"secret\",\"redacted\":true},\"outcome\":{\"changed\":[\"secret\"],\"focus\":\"secret\"}}",
  )
  let plain = record("type", "name", "Ada", name, before, before)
  assert_true(plain.stringify().contains("\"text\":\"Ada\""))
  let session : Session = {
    id: "live-1",
    token: "t",
    role: Agent,
    provider: Provider::new("http://127.0.0.1:1"),
    target: Json::null(),
    runtime: Json::null(),
    binding: false,
    latest: Json::null(),
    wire: "s1",
    scenario: "demo",
    variant: Json::null(),
    actions: [typed, plain],
    lost: "",
  }
  assert_false(session.recording().stringify().contains("hunter2"))
}

///|
test "a scroll takes whole scene points only, none when it names none" {
  let request : Map[String, Json] = {
    "dx": Json::number(0.0),
    "dy": Json::number(-112.0),
    "half": Json::number(0.5),
    "word": Json::string("down"),
  }
  assert_eq((delta(request, "dx"), delta(request, "dy")), (0, -112))
  assert_eq(delta(request, "absent"), 0)
  for key in ["half", "word"] {
    let refused = try {
      ignore(delta(request, key))
      ""
    } catch {
      Failed(code~, ..) => code
    }
    assert_eq(refused, "invalid argument", msg=key)
  }
}
