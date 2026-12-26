///|
/// The one port of the service: whatever holds it, the service moves to no
/// other (ADR 0017).
pub let port : Int32 = 47127

///|
/// The one address of the service: the passkey is of `localhost`.
let url : String = "http://localhost:\{port}"

///|
/// The agent's label in launchd.
let label : String = "com.github.sunfmin.moonlight"

///|
extern "C" fn uid() -> Int32 = "moonlight_uid"

///|
/// The user's desktop session in launchd, which loads the agents of
/// ~/Library/LaunchAgents at each login.
fn domain() -> String {
  "gui/\{uid()}"
}

///|
fn home(env : Map[String, String]) -> String {
  env.get("HOME").unwrap_or("")
}

///|
/// The agent's file, which says whether the service is installed.
fn file(env : Map[String, String]) -> String {
  "\{home(env)}/Library/LaunchAgents/\{label}.plist"
}

///|
/// Where launchd writes what the service says.
fn log(env : Map[String, String]) -> String {
  "\{home(env)}/Library/Logs/moonlight/serve.log"
}

///|
/// The path of the program started as `program`, `argv[0]`: that path, or
/// where `PATH` finds that name. Its links are kept as they are.
pub async fn started(program : String, env : Map[String, String]) -> String {
  guard !program.contains("/") else { return program }
  for dir in env.get("PATH").unwrap_or("").split(":") {
    if dir != "" && @fs.exists("\{dir}/\{program}") {
      return "\{dir}/\{program}"
    }
  }
  program
}

///|
/// The path that names the program at `real` across upgrades: Homebrew keeps
/// each version in a directory of its own, `Cellar/<formula>/<version>`,
/// and `opt/<formula>` at the one installed.
fn lasting(real : String) -> String {
  guard real.split_once("/Cellar/") is Some((prefix, rest)) &&
    rest.split_once("/") is Some((formula, rest)) &&
    rest.split_once("/") is Some((_, inside)) else {
    return real
  }
  "\{prefix}/opt/\{formula}/\{inside}"
}

///|
fn xml(text : String) -> String {
  text
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
}

///|
/// The agent's definition: `program` serving the default store, started at
/// login and again whenever it ends, with the installing shell's PATH (a
/// note's delivery runs git and factorium) and XDG directories.
fn definition(program : String, env : Map[String, String]) -> String {
  let kept = ["PATH", "XDG_DATA_HOME", "XDG_STATE_HOME"]
    .filter_map(name => {
      env
      .get(name)
      .map(value => {
        "    <key>\{name}</key>\n    <string>\{xml(value)}</string>\n"
      })
    })
    .join("")
  let args = [program, "serve", "--port", port.to_string(), "--until-upgraded"]
    .map(arg => "    <string>\{xml(arg)}</string>\n")
    .join("")
  let log = xml(log(env))
  (
    $|<?xml version="1.0" encoding="UTF-8"?>
    $|<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    $|<!-- Written by `moonlight service install`: run it again rather than edit this. -->
    $|<plist version="1.0">
    $|<dict>
    $|  <key>Label</key>
    $|  <string>\{label}</string>
    $|  <key>ProgramArguments</key>
    $|  <array>
    $|\{args}  </array>
    $|  <key>EnvironmentVariables</key>
    $|  <dict>
    $|\{kept}  </dict>
    $|  <key>RunAtLoad</key>
    $|  <true/>
    $|  <key>KeepAlive</key>
    $|  <true/>
    $|  <key>StandardOutPath</key>
    $|  <string>\{log}</string>
    $|  <key>StandardErrorPath</key>
    $|  <string>\{log}</string>
    $|</dict>
    $|</plist>
    $|
  )
}

///|
/// What `command` prints with `args`, and its exit code; what went wrong and
/// 127 when it does not run.
async fn ran(command : String, args : Array[String]) -> (Int32, String) {
  let result = @process.run(
    command,
    args,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  ) catch {
    error if @async.is_being_cancelled() => raise error
    error => return (127, "`\{command}` does not run: \{error}")
  }
  (result.exit_code, result.stdout_text() + result.stderr_text())
}

///|
/// A process that listens on a port.
#derive(Eq, Debug, ToJson)
pub struct Holder {
  pid : Int32
  command : String
}

///|
/// The processes in `lsof -Fpc`'s answer, a line `p<pid>` then one
/// `c<command>` for each.
fn held(listing : String) -> Array[Holder] {
  let holders = []
  let mut pid = 0
  for line in listing.split("\n") {
    if line.strip_prefix("p") is Some(digits) {
      pid = @string.parse_int(digits) catch { _ => 0 }
    } else if line.strip_prefix("c") is Some(command) && pid > 0 {
      holders.push({ pid, command: command.to_owned(), })
    }
  }
  holders
}

///|
/// The processes that listen on `port`, as far as this user may see: another
/// user's is not among them.
pub async fn holders(port : Int32) -> Array[Holder] {
  let (_, listing) = ran("lsof", [
    "-nP",
    "+c0",
    "-iTCP:\{port}",
    "-sTCP:LISTEN",
    "-Fpc",
  ])
  held(listing)
}

///|
/// That `holder` has `port`, and where to look at it.
pub fn Holder::found(self : Holder, port : Int32) -> @core.Finding {
  {
    finding: "port \{port} is held by process \{self.pid} (\{self.command}), and moonlight moves to no other port",
    fix: "see what it is with `ps -o pid,lstart,command -p \{self.pid}`, and end it if it is not needed",
  }
}

///|
/// The pid in `launchctl print`'s answer, a line `pid = <pid>`: none when
/// the service is loaded but does not run.
fn pid_in(state : String) -> Int32? {
  for line in state.split("\n") {
    if line.trim().strip_prefix("pid = ") is Some(digits) {
      return Some(@string.parse_int(digits)) catch { _ => None }
    }
  }
  None
}

///|
/// The service's process, as launchd knows it: none when it is not loaded,
/// or does not run now.
async fn running() -> Int32? {
  let (code, state) = ran("launchctl", ["print", "\{domain()}/\{label}"])
  guard code == 0 else { return None }
  pid_in(state)
}

///|
/// Every process in `holders` but the service's own, `pid`: each keeps it
/// from its port, installed or not.
fn conflicts(
  installed~ : Bool,
  pid~ : Int32?,
  holders~ : Array[Holder],
) -> Array[@core.Finding] {
  let next = if installed {
    "; the service takes the port within seconds of its end"
  } else {
    "; then `\{@core.binary} service install` keeps Moonlight there"
  }
  holders
  .filter(h => Some(h.pid) != pid)
  .map(h => {
    let { finding, fix, } = h.found(port)
    { finding, fix: fix + next, }
  })
}

///|
/// What keeps the service from its address: the conflicts, or, installed
/// with nothing on its port, that it does not run or listen.
fn judged(
  installed~ : Bool,
  pid~ : Int32?,
  holders~ : Array[Holder],
  log~ : String,
) -> Array[@core.Finding] {
  guard installed && holders.is_empty() else {
    return conflicts(installed~, pid~, holders~)
  }
  match pid {
    Some(pid) =>
      [
        {
          finding: "the service runs as process \{pid}, but no process of yours listens on port \{port}: it is starting, or another user's process holds the port",
          fix: "read the end of \{log}, and run this again in a few seconds",
        },
      ]
    None =>
      [
        {
          finding: "the service is installed but does not run, so \{url} does not answer",
          fix: "read the end of \{log}, then run `\{@core.binary} service install` again",
        },
      ]
  }
}

///|
/// What keeps the service from its address, for `doctor`: none where it is
/// not installed and its port is free.
pub async fn findings(env : Map[String, String]) -> Array[@core.Finding] {
  judged(
    installed=@fs.exists(file(env)),
    pid=running(),
    holders=holders(port),
    log=log(env),
  )
}

///|
/// The service as it is now, and its definition as `install` would write it
/// for the program started as `program`.
pub async fn show(env : Map[String, String], program : String) -> @core.Answer {
  let installed = @fs.exists(file(env))
  let pid = running()
  let holders = holders(port)
  let body : Json = {
    "service": label,
    "url": url,
    "installed": installed,
    "pid": match pid {
      Some(pid) => Json::number(pid.to_double())
      None => Json::null()
    },
    "holders": ToJson::to_json(holders),
    "findings": ToJson::to_json(
      judged(installed~, pid~, holders~, log=log(env)),
    ),
    "file": file(env),
    "log": log(env),
    "definition": definition(lasting(@fs.realpath(started(program, env))), env),
  }
  Receipt(body=body.stringify())
}

///|
/// Writes the agent's definition and has launchd load it, in place of one
/// loaded before.
pub async fn install(
  env : Map[String, String],
  program : String,
) -> @core.Answer {
  let file = file(env)
  let program = lasting(@fs.realpath(started(program, env)))
  for path in [file, log(env)] {
    let dir = path[:path.rev_find("/").unwrap_or(0)].to_owned()
    @fs.mkdir(dir, recursive=true, allow_existing=true)
  }
  @fs.write_text(file, definition(program, env), create_mode=CreateOrTruncate)
  ran("launchctl", ["bootout", "\{domain()}/\{label}"]) |> ignore
  // launchd refuses to load it while the one before is still ending.
  let mut refusal = ""
  for wait in [0, 200, 500, 1000, 2000, 4000] {
    @async.sleep(wait)
    let (code, said) = ran("launchctl", ["bootstrap", domain(), file])
    if code == 0 {
      let body : Json = {
        "installed": file,
        "service": label,
        "url": url,
        "findings": ToJson::to_json(
          conflicts(installed=true, pid=running(), holders=holders(port)),
        ),
      }
      return Receipt(body=body.stringify())
    }
    refusal = said.trim().to_owned()
  }
  @core.Answer::refuse(
    ServiceNotLoaded,
    "launchd did not load \{file}: \{refusal}",
    "log in to this Mac's desktop as this user, whose session keeps the service, then run `\{@core.binary} service install` again",
  )
}

///|
/// Has launchd end the service, and deletes its definition.
pub async fn remove(env : Map[String, String]) -> @core.Answer {
  let file = file(env)
  let removed = @fs.exists(file)
  ran("launchctl", ["bootout", "\{domain()}/\{label}"]) |> ignore
  @fs.remove(file, allow_missing=true)
  let body : Json = { "removed": removed, "file": file }
  Receipt(body=body.stringify())
}

///|
/// Waits until the program at `path` is another version than `running`, its
/// `--version`, and answers that one's. The program is asked only when its
/// file changed: on a look `every` ms. One
/// missing, as an upgrade links it anew, or that does not run, is no version.
pub async fn upgraded(
  path : String,
  running~ : String,
  every~ : Int32 = 1000,
) -> String {
  let mut asked = None
  while true {
    let now = Some((@fs.realpath(path), @fs.ctime(path))) catch {
      error if @async.is_being_cancelled() => raise error
      _ => None
    }
    if now is Some(_) && now != asked {
      asked = now
      let (code, said) = ran(path, ["--version"])
      let version = said.trim().to_owned()
      if code == 0 && version != running && version.has_prefix(@core.binary) {
        return version
      }
    }
    @async.sleep(every)
  }
  running
}
