///|
/// Whether the process `pid` runs and is this user's.
extern "C" fn process_runs(pid : Int32) -> Bool = "moonlight_process_runs"

///|
/// The registry's directory in `env`, where each running provider keeps a
/// file of its own (the protocol's ADR 0010): XDG's state directory has a
/// relative path ignored.
pub fn registry(env : Map[String, String]) -> String {
  let state = match env.get("XDG_STATE_HOME") {
    Some(dir) if dir.has_prefix("/") => dir
    _ => env.get("HOME").unwrap_or("") + "/.local/state"
  }
  state + "/moonlight-protocol/providers"
}

///|
/// What a provider's file in the registry claims: where it listens, its
/// process, the app it shows and the package it serves, and the profile and the name its status then answers.
priv struct Claim {
  provider : Provider
  pid : Int32
  profile : Json
  name : Json
}

///|
/// The claim in a registry file's `text`, none when the file is not a
/// Registration, its url is not loopback by the letter, or its process is
/// gone: nothing of it is then connected to.
fn claim(text : String) -> Claim? {
  guard @wire.parsed(text) is Object(o) &&
    o.get("url") is Some(String(url)) &&
    o.get("pid") is Some(Number(pid, ..)) &&
    o.get("profile") is Some(String(_) as profile) &&
    o.get("provider") is Some(String(_) as name) &&
    o.get("runtimes") is Some(Array(_)) &&
    o.get("started") is Some(String(_)) else {
    return None
  }
  let provider = Provider::new(url) catch { _ => return None }
  guard provider.base == url && pid >= 1 && process_runs(pid.to_int()) else {
    return None
  }
  let served = match o.get("package") {
    Some(String(root)) => root
    _ => ""
  }
  Some({
    provider: { ..provider, app: App::of(o.get("app")), served, },
    pid: pid.to_int(),
    profile,
    name,
  })
}

///|
/// Whether the provider's status answers as its file says.
async fn Claim::holds(self : Claim) -> Bool noraise {
  self.provider.status() is Some(Object(s)) &&
  s.get("moonlight:provider") == Some(self.name) &&
  s.get("moonlight:profiles") is Some(Array(served)) &&
  served.contains(self.profile)
}

///|
/// How many looks in a row a provider found before may leave unanswered: a
/// busy host answers late, and a provider that leaves ends its sessions.
let patience : Int32 = 2

///|
/// A provider the registry led to, and the looks since it last answered.
priv struct Found {
  provider : Provider
  pid : Int32
  missed : Int32
}

///|
/// Looks at the registry `directory` once: the providers that run by it join
/// those given at the start, and one whose file or process is gone, or that
/// stopped answering, leaves, its sessions ended. The given ones stay
/// whatever the registry says, which may name their app. No file is removed:
/// that is another reader's to do.
pub async fn Sessions::discover(
  self : Sessions,
  directory : String,
) -> Unit noraise {
  let names = @fs.readdir(directory, sort=true) catch { _ => [] }
  let claims : Array[Claim] = []
  for name in names {
    guard name.has_suffix(".json") && !name.has_prefix(".") else { continue }
    let text = @fs.read_text("\{directory}/\{name}") catch { _ => continue }
    if claim(text) is Some(c) {
      claims.push(c)
    }
  }
  let held = @async.all(claims.map(c => () => c.holds())) catch { _ => return }
  let running = [ for i, c in claims if held[i] => c ]
  let found : Map[String, Found] = Map([])
  for i, c in claims {
    let base = c.provider.base
    let given = self.given.search_by(p => p.base == base)
    // Another process at the same port is another provider.
    let was = match self.found.get(base) {
      Some(f) if f.pid == c.pid => Some(f)
      _ => None
    }
    if held[i] {
      let before = match given {
        Some(g) => self.given[g].app
        None => was.bind(f => f.provider.app)
      }
      let app = match c.app(running) {
        None => before
        named => named
      }
      let provider = { ..c.provider, app, }
      match given {
        Some(g) => self.given[g] = provider
        None => found[base] = { provider, pid: c.pid, missed: 0, }
      }
    } else if given is None &&
      !found.contains(base) &&
      was is Some(was) &&
      was.missed < patience {
      found[base] = { ..was, missed: was.missed + 1, }
    }
  }
  let before = self.found
  self.found = found
  // Another process at a port may serve other scenes.
  self.scenes.retain((base, _) => {
    self.given.iter().any(p => p.base == base) ||
    found.get(base).map(f => f.pid) == before.get(base).map(f => f.pid)
  })
  self.map.retain((_, s) => {
    let base = s.provider.base
    self.given.iter().any(p => p.base == base) ||
    (
      found.get(base) is Some(now) &&
      before.get(base) is Some(was) &&
      now.pid == was.pid
    )
  })
}

///|
/// The app the claim's provider shows: the one it names, else the one its
/// package's other endpoints among `running` name, where they name one
/// alone. An iOS endpoint names none for a package that is no project.
fn Claim::app(self : Claim, running : Array[Claim]) -> App? {
  guard self.provider.app is None && self.provider.served != "" else {
    return self.provider.app
  }
  let named = []
  for c in running {
    if c.provider.served == self.provider.served &&
      c.provider.app is Some(app) &&
      !named.contains(app) {
      named.push(app)
    }
  }
  match named {
    [app] => Some(app)
    _ => None
  }
}
