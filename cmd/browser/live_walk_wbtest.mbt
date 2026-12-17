///|
/// The scenes of the two apps a walk goes between: they share none.
let walked : Map[String, Array[String]] = {
  "Bean": ["list-loaded", "brew"],
  "Tea": ["shelf", "detail"],
}

///|
/// Walks of the page between Bean and Tea, each step drawn from a fixed seed:
/// an app or a scene chosen, a platform, a sign-in, the apps' providers
/// coming and going, sessions opened late, polled and ended under the page.
/// No open asks an app for another app's scene, and none the owner left
/// for another app is shown (moonlight#68).
test "walks between two apps that share no scene ask each only for its own" {
  let names = ["Bean", "Tea"]
  let mut seed = 68
  let draw = (n : Int32) => {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff
    (seed >> 8) % n
  }
  for walk in 0..<1500 {
    let mut s = two_apps()
    // The server: each session's app, and the opens it has yet to answer,
    // by round, with the app each asked for and whether the owner left it.
    let sessions : Map[String, String] = Map([])
    let pending : Array[(Int32, String, Bool)] = []
    let steps : Array[String] = []
    for step in 0..<40 {
      let l = s.live
      let mut answering = false
      let message : LiveMsg? = match draw(10) {
        0 =>
          Some(
            listing(
              match draw(3) {
                0 => [("Bean", ["ios/iphone"])]
                1 => [("Tea", ["ios/iphone", "macos/mac"])]
                _ =>
                  [
                    ("Bean", ["ios/iphone"]),
                    ("Tea", ["ios/iphone", "macos/mac"]),
                  ]
              },
            ),
          )
        1 => {
          let name = names[draw(2)]
          Some(App("\{name} (/\{name})", ""))
        }
        // The button shows only where no session is.
        2 if l.id == "" => Some(Start)
        3 => Some(Known(draw(2) == 0))
        4 =>
          pending
          .pop()
          .map(open => {
            let id = "live-\{walk}-\{step}"
            sessions[id] = open.1
            answering = open.2
            Entered(open.0, true, opened(id, open.1, "ios/iphone"))
          })
        5 | 6 =>
          sessions
          .get(l.id)
          .map(app => {
            let own = walked[app]
            if draw(2) == 0 {
              Of(l.id, stated(own[draw(2)], variant("light"), step + 1))
            } else {
              Of(l.id, listed(own.map(id => (id, id, [variant("light")]))))
            }
          })
        7 if l.id != "" =>
          Some(
            Of(l.id, Stated("{\"error\":\"会话已结束\",\"ended\":true}")),
          )
        8 => Some(Platform(["ios/iphone", "macos/mac"][draw(2)]))
        9 =>
          l.apps.get(draw(2)).map(app => App(app.id, walked[app.name][draw(2)]))
        _ => None
      }
      guard message is Some(message) else { continue }
      steps.push(said(message))
      let before = s.live
      s = update(s, Lived(message), silent).0
      if message is App(id, _) && id != before.app && s.live.app == id {
        let app = id.split(" ").next().unwrap().to_owned()
        pending.mapi_in_place((_, open) => {
          (open.0, open.1, open.2 || open.1 != app)
        })
      }
      if answering && s.live.id != before.id {
        fail(
          "walk \{walk}: an open left for another app was shown: \{steps.join(", ")}",
        )
      }
      guard s.live.round != before.round && s.live.busy else { continue }
      guard start_body(s.live) is Object({ "app": String(id), .. } as body) else {
        continue
      }
      let app = id.split(" ").next().unwrap().to_owned()
      if body.get("scenario") is Some(String(scene)) &&
        !walked[app].contains(scene) {
        fail("walk \{walk}: \{app} was asked for \{scene}: \{steps.join(", ")}")
      }
      pending.push((s.live.round, app, false))
    }
  }
}

///|
/// A step of a walk, as its failure names it.
fn said(m : LiveMsg) -> String {
  match m {
    Discovered(body) =>
      "listing" +
      (if body.contains("Bean") { " Bean" } else { "" }) +
      (if body.contains("Tea") { " Tea" } else { "" })
    App(app, scene) => "App(\{app}, \{scene})"
    Start => "Start"
    Known(known) => "Known(\{known})"
    Entered(round, _, body) => "Entered(\{round}, \{body})"
    Of(id, Stated(body)) => "Stated(\{id}, \{body})"
    Of(id, Listed(_)) => "Listed(\{id})"
    Platform(key) => "Platform(\{key})"
    _ => "?"
  }
}
