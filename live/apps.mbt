///|
/// The app a provider's sessions show, as it names it (`moonlight:app`, and
/// its registration's `app`): the project its screens are filed under, and
/// its source repository's Git `origin` and local `root`, "" when the
/// provider knows none.
#derive(Eq)
pub(all) struct App {
  project : String
  origin : String
  root : String
}

///|
/// The app in `json`, none when it names no project or no origin.
fn App::of(json : Json?) -> App? {
  guard json is Some(Object(o)) else { return None }
  let text = (key : String) => {
    match o.get(key) {
      Some(String(s)) => s
      _ => ""
    }
  }
  let app = {
    project: text("project"),
    origin: text("origin"),
    root: text("root"),
  }
  if app.project != "" && app.origin != "" {
    Some(app)
  } else {
    None
  }
}

///|
/// The app's id, its project and its source: the same whatever else runs.
fn App::id(self : App) -> String {
  "\{self.project} (\{if self.root == "" { self.origin } else { self.root }})"
}

///|
/// The id of the app the provider shows: where it names none, the package it
/// serves, else its url.
fn Provider::app_id(self : Provider) -> String {
  match self.app {
    Some(app) => app.id()
    None if self.served != "" => self.served
    None => self.base
  }
}

///|
/// One app a session can be opened on, and its providers: one per host, such
/// as its iOS and its macOS endpoint. Its name is its project, or its id
/// where another app here has the same project, or it has none.
priv struct Running {
  id : String
  project : String
  name : String
  providers : Array[Provider]
}

///|
/// The apps that run now, by name whatever order they were found in.
fn Sessions::apps(self : Sessions) -> Array[Running] {
  let by_id : Map[String, Array[Provider]] = Map([])
  for p in self.providers() {
    by_id.get_or_init(p.app_id(), () => []).push(p)
  }
  let projects = by_id
    .values()
    .map(ps => ps[0].app.map(a => a.project).unwrap_or(""))
    .collect()
  let apps = []
  for id, providers in by_id {
    let project = projects[apps.length()]
    let alone = project != "" &&
      projects.iter().filter(p => p == project).count() == 1
    apps.push({
      id,
      project,
      name: if alone {
        project
      } else {
        id
      },
      providers,
    })
  }
  apps.sort_by((a, b) => a.name.lexical_compare(b.name))
  apps
}

///|
/// The names of `apps`, for a refusal to list.
fn names(apps : Array[Running]) -> String {
  apps.map(a => a.name).join("、")
}

///|
/// The app a session is of, `{"id", "name"}`, as `/live/targets` lists it.
pub fn Sessions::app(self : Sessions, session : Session) -> Json {
  let id = self
    .providers()
    .iter()
    .find_first(p => p.base == session.provider.base)
    .unwrap_or(session.provider)
    .app_id()
  let name = self.apps().iter().find_first(a => a.id == id).map(a => a.name)
  { "id": id, "name": name.unwrap_or(id) }
}

///|
/// The provider to open a session on for `target`, `null` for none, of the
/// app `asked`, its name or id, or "" where only one can serve it. No other
/// app ever stands in: a name nobody has, one several have, and none given
/// where several apps could serve are refused with the choices.
async fn Sessions::choose(
  self : Sessions,
  asked : String,
  target : Json,
) -> Provider raise Failed {
  let key = @review.target_key(target)
  guard target is Null || key != "" else {
    raise Failed(
      code="invalid argument",
      reason="",
      message="a target needs platform and deviceFamily",
    )
  }
  let runtimes = if target is Null { [] } else { self.runtimes() }
  let all = self.apps()
  let refused = (reason, message) => {
    Failed(code="session not created", reason~, message~)
  }
  guard !all.is_empty() else {
    raise refused(
      "no-provider", "没有连接提供方：启动一个会登记自己的提供方（例如 tide-xcode live <dir>），或用 moonlight serve --provider 指定",
    )
  }
  let apps = if asked == "" {
    all
  } else {
    match all.filter(a => a.id == asked) {
      [] => all.filter(a => a.project == asked)
      exact => exact
    }
  }
  guard !apps.is_empty() else {
    raise refused(
      "app-unavailable",
      "没有叫 \{asked} 的 App 在运行。现在有：\{names(all)}",
    )
  }
  // The first provider of each app that serves the target.
  let serving = apps.filter_map(app => {
    let provider = if target is Null {
      app.providers.get(0)
    } else {
      app
      .runtimes(runtimes)
      .iter()
      .find_first(r => @review.satisfies(r.1, target))
      .map(r => r.0)
    }
    provider.map(p => (app, p))
  })
  match serving {
    [(_, provider)] => provider
    [] =>
      match apps {
        [app] if asked != "" =>
          raise unavailable(
            key,
            app.runtimes(runtimes).map(r => r.1),
            app=app.name,
          )
        _ => raise unavailable(key, runtimes.map(r => r.1))
      }
    several => {
      let which = if asked == "" {
        "没有指定 App"
      } else {
        "不止一个 App 叫 \{asked}"
      }
      raise refused(
        "app-ambiguous",
        "\{which}，能开\{@review.target_label(key)}的有：\{names(several.map(s => s.0))}。用 app 指定一个：POST /live {\"app\": \"\{several[0].0.name}\", …}",
      )
    }
  }
}

///|
/// The runtimes among `all` that are this app's.
fn Running::runtimes(
  self : Running,
  all : Array[(Provider, Json)],
) -> Array[(Provider, Json)] {
  all.filter(r => r.0.app_id() == self.id)
}

///|
/// Keeps the app a session of the provider at `base` answered it shows, so
/// one that registers none is listed by it from then on.
fn Sessions::learn(self : Sessions, base : String, app : App) -> Unit {
  let named = (p : Provider) => {
    if p.base == base {
      { ..p, app: Some(app), }
    } else {
      p
    }
  }
  for i, p in self.given {
    self.given[i] = named(p)
  }
  if self.found.get(base) is Some(f) {
    self.found[base] = { ..f, provider: named(f.provider), }
  }
}

///|
/// The scenes of every app, for a search over all of them: `{"apps": [{"id",
/// "scenarios": [{"id", "title"}]}]}`, an app whose provider does not answer
/// with none. A provider lists its scenes only to a session, so each is asked
/// once in one of its own, closed at once: the Mac's where the app has one, as
/// an app's hosts share its scenes.
pub async fn Sessions::scenes(self : Sessions) -> Json {
  let runtimes = self.runtimes()
  let mac = @review.target_of_key("macos/mac")
  let rows = @async.all(
    self
    .apps()
    .map(app => {
      () => {
        let provider = app
          .runtimes(runtimes)
          .iter()
          .find_first(r => @review.satisfies(r.1, mac))
          .map(r => r.0)
          .unwrap_or(app.providers[0])
        let row : Json = {
          "id": app.id,
          "scenarios": self.scenes_of(provider) catch {
            _ => []
          },
        }
        row
      }
    }),
  )
  { "apps": Json::array(rows) }
}

///|
/// The scenes `provider` lists, kept for as long as it runs.
async fn Sessions::scenes_of(
  self : Sessions,
  provider : Provider,
) -> Json raise Failed {
  if self.scenes.get(provider.base) is Some(known) {
    return known
  }
  let made = provider.call(Post, "/session", body={
    "capabilities": { "alwaysMatch": { "moonlight:profile": profile } },
  })
  guard made is Object(m) && m.get("sessionId") is Some(String(wire)) else {
    raise Failed(code="session not created", reason="", message="no session")
  }
  defer (@async.protect_from_cancel(() => {
    ignore(provider.call(Delete, "/session/\{wire}"))
  }) catch {
    _ => ()
  })
  let listed = provider.call(Get, "/session/\{wire}/moonlight/scenarios")
  let scenes : Map[String, Json] = Map([])
  for v in @wire.variants_of(listed) {
    scenes[v.scenario] = { "id": v.scenario, "title": v.title }
  }
  let scenes = Json::array(scenes.values().collect())
  self.scenes[provider.base] = scenes
  scenes
}
