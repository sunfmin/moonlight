///|
priv suberror Local {
  Local(String)
}

///|
priv struct Repository {
  root : String
  key : String
}

///|
async fn git(dir : String, args : Array[String]) -> String {
  // Inspect the given tree even when the caller has Git overrides.
  let env = @env.get_env_vars().filter((key, _) => {
    !key.has_prefix("GIT_") ||
    key == "GIT_ALLOW_PROTOCOL" ||
    key == "GIT_CONFIG_NOSYSTEM"
  })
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
/// Discard user info, query and fragment before comparing origins.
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
/// Use the primary tree for flows even if the tree with the renders goes away.
async fn repository(dir : String) -> Repository {
  let trees = git(dir, [
    "rev-parse", "--path-format=absolute", "--show-toplevel", "--git-common-dir",
  ])
  guard trees.split("\n").to_array() is [top, common] else {
    raise Local("找不到 Git 工作树，请用 --repo 重新导入")
  }
  let root = @fs.realpath(common.strip_suffix("/.git").unwrap_or(top))
  guard @fs.exists(root + "/.git") else {
    raise Local("找不到 Git 工作树，请用 --repo 重新导入")
  }
  let key = origin(root, git(root, ["remote", "get-url", "origin"]))
  { root, key, }
}
