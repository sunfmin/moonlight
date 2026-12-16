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
  guard @wire.controls_of(before) is [secret, name] else { fail("fixture") }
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
    served: "",
    app: None,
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

///|
async test "a scroll finds its container by the frame as the provider gave it, as the browser's wheel does" {
  let provider = Provider::new("http://127.0.0.1:1")
  let sessions = Sessions::new([provider])
  let session : Session = {
    id: "live-1",
    token: "t",
    role: Owner,
    provider,
    target: Json::null(),
    runtime: Json::null(),
    served: "",
    app: None,
    binding: false,
    latest: Json::null(),
    wire: "s1",
    scenario: "",
    variant: Json::null(),
    actions: [],
    lost: "",
  }
  // The fixture of the browser's test of the same point (cmd/browser).
  let controls = @wire.controls_of({
    "controls": [
      {
        "element": "e-feed",
        "semanticId": "feed",
        "rect": { "x": 10.5, "y": 100, "width": 300, "height": 400 },
        "traits": ["scrollable"],
      },
    ],
  })
  async fn scrolled(x : Double) -> String {
    let request : Map[String, Json] = {
      "x": Json::number(x),
      "y": Json::number(200),
      "dy": Json::number(10),
    }
    try {
      ignore(sessions.scroll(session, request, controls[0], controls))
      ""
    } catch {
      Failed(reason~, ..) => reason
    }
  }
  // Left of the list's frame: no container, the provider never asked.
  assert_eq(scrolled(10.2), "not-scrollable")
  // On it: the scroll goes to the provider, here one that does not answer.
  assert_eq(scrolled(10.5), "provider-unreachable")
}

///|
test "a session is annotated only when its provider names both the app's project and its origin" {
  let provider = Provider::new("http://127.0.0.1:1")
  let with_app = (app : Json) => {
    let session : Session = {
      id: "live-1",
      token: "t",
      role: Owner,
      provider,
      target: Json::null(),
      runtime: Json::null(),
      served: "1.4",
      app: App::of(Some(app)),
      binding: false,
      latest: Json::null(),
      wire: "s1",
      scenario: "",
      variant: Json::null(),
      actions: [],
      lost: "",
    }
    session.annotation()
  }
  assert_eq(with_app({ "project": "Sky", "origin": "git@host:sky" }), "")
  let halves : Array[Json] = [
    { "project": "Sky" },
    { "origin": "git@host:sky" },
  ]
  for half in halves {
    assert_true(with_app(half).contains("moonlight:app"), msg=half.stringify())
  }
}

///|
test "the registry is under XDG's state directory, or home's where that is unset or relative" {
  let at = (env : Map[String, String]) => registry(env)
  assert_eq(
    at({ "XDG_STATE_HOME": "/s", "HOME": "/h" }),
    "/s/moonlight-protocol/providers",
  )
  for env in [{ "HOME": "/h" }, { "XDG_STATE_HOME": "s", "HOME": "/h" }] {
    assert_eq(at(env), "/h/.local/state/moonlight-protocol/providers")
  }
}
