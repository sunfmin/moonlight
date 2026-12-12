///|
priv struct Repository {
  root : String
  key : String
  name : String
}

///|
async fn git(dir : String, args : Array[String]) -> String {
  let env = host_env()
  let result = @process.run(
    "git",
    ["-C", dir, ..args],
    inherit_env=false,
    extra_env=env,
    stdin=Empty,
    stdout=Collect,
    stderr=Discard,
  )
  result.stdout_text().trim_end(chars="\n\r").to_owned()
}

///|
/// Keep the host and repository path case-sensitive except for DNS.
/// Discard user info, query and fragment before deriving any public name.
async fn origin(root : String, raw : String) -> String {
  let url = raw
    .split("#")
    .next()
    .unwrap()
    .split("?")
    .next()
    .unwrap()
    .trim_end(chars="/")
  guard !url.is_empty() && !url.contains("\n") else {
    raise Local("无法确认 Git origin，请检查仓库配置")
  }
  if url.has_prefix("file://") || !url.contains(":") || url.has_prefix("/") {
    let path = url.strip_prefix("file://").unwrap_or(url)
    let absolute = if path.has_prefix("/") {
      path.to_owned()
    } else {
      "\{root}/\{path}"
    }
    return @fs.realpath(absolute)
  }
  let (host, path) = if url.split_once("://") is Some((scheme, rest)) &&
    scheme is ("https" | "http" | "ssh" | "git") &&
    rest.split_once("/") is Some(pair) {
    pair
  } else if !url.contains("://") && url.split_once(":") is Some(pair) {
    pair
  } else {
    raise Local("无法确认 Git origin，请检查仓库配置")
  }
  let domain = host.rev_after("@").unwrap_or(host)
  guard domain != "" && path != "" && !domain.contains("/") else {
    raise Local("无效的 Git origin，请检查仓库配置")
  }
  let host = domain.to_lower()
  let default_port = if url.has_prefix("ssh://") {
    ":22"
  } else if url.has_prefix("https://") {
    ":443"
  } else {
    ""
  }
  let path = path.trim_start(chars="/")
  "\{host.strip_suffix(default_port).unwrap_or(host)}/\{path.strip_suffix(".git").unwrap_or(path)}"
}

///|
/// Linked worktrees share the primary tree's .git directory. Register that
/// stable worktree even if the tree containing the renders goes away.
async fn repository(dir : String) -> Repository {
  let trees = git(dir, [
    "rev-parse", "--path-format=absolute", "--show-toplevel", "--git-common-dir",
  ])
  guard trees.split("\n").to_array() is [top, common] else {
    raise Local("找不到 Git 工作树，请用 --repo 重新导入")
  }
  let root = @fs.realpath(common.strip_suffix("/.git").unwrap_or(top))
  from_root(root)
}

///|
async fn from_root(root : String) -> Repository {
  guard @fs.exists(root + "/.git") else { raise Local(no_source) }
  let key = origin(root, git(root, ["remote", "get-url", "origin"]))
  Repository::new(root, key)
}

///|
fn Repository::new(root : String, key : String) -> Repository {
  let last = key.rev_after("/").unwrap_or(key[:])
  let name = last.strip_suffix(".git").unwrap_or(last).to_owned()
  { root, key, name, }
}

///|
async fn Repository::base(repo : Repository) -> String {
  let refs = git(repo.root, [
      "for-each-ref", "--format=%(refname) %(symref)", "refs/heads", "refs/remotes/origin",
    ])
    .split("\n")
    .to_array()
  for base in ["main", "master"] {
    if refs.contains("refs/remotes/origin/HEAD refs/remotes/origin/\{base}") {
      return base
    }
  }
  for prefix in ["refs/remotes/origin/", "refs/heads/"] {
    let candidates = ["main", "master"].filter(b => {
      refs.contains("\{prefix}\{b} ")
    })
    match candidates {
      [base] => return base
      [] => continue
      _ => break
    }
  }
  raise Local(
    "无法确定 main 或 master，请设置 origin/HEAD 后重新导入",
  )
}

///|
async fn Repository::role(repo : Repository) -> String? {
  guard @env.get_env_var("HOME") is Some(home) && home.has_prefix("/") else {
    return None
  }
  let roles = home + "/.local/share/roles/"
  let files = @fs.readdir(repo.root)
  let role = if files.contains("moon.mod") {
    "moonbit-web-cli"
  } else if files
    .iter()
    .any(f => f.has_suffix(".xcodeproj") || f.has_suffix(".xcworkspace")) {
    "ios-private-ml-app"
  } else {
    "web-cli"
  }
  for name in [role, "web-cli"] {
    if @fs.exists(roles + name + "/rolesmith.toml") {
      return Some(roles + name)
    }
  }
  None
}
