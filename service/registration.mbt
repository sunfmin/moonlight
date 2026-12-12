///|
priv suberror Local {
  Local(String)
}

///|
#derive(@json.FromJson)
priv struct Checkout {
  name : String
  path : String
  base : String
  proving : String
}

///|
fn valid_name(name : String) -> Bool {
  name != "" &&
  !name.has_prefix("-") &&
  name != "." &&
  name != ".." &&
  name
  .iter()
  .all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '-' | '_' | '.'))
}

///|
async fn checkouts() -> Array[Checkout] {
  let entries : Array[Checkout] = @json.from_json(
    factorium(["checkout", "list"]),
  )
  for c in entries {
    guard valid_name(c.name) && c.path.has_prefix("/") else {
      raise Refusal("invalid")
    }
  }
  entries
}

///|
async fn Checkout::repository(c : Checkout) -> Repository? {
  Some(from_root(@fs.realpath(c.path))) catch {
    _ => None
  }
}

///|
async fn Repository::registered(
  repo : Repository,
  entries : Array[Checkout],
) -> Checkout? {
  let matches = []
  let mut conflict = false
  for c in entries {
    if c.repository() is Some(other) && repo.key == other.key {
      matches.push(c)
    } else if c.name == repo.name || c.path == repo.root {
      conflict = true
    }
  }
  match matches {
    [c] => Some(c)
    [] if !conflict => None
    [] =>
      raise Local(
        "Factorium 同名或同路径项目不匹配，请核对后用 moonlight bind 指定",
      )
    _ =>
      raise Local(
        "多个 Factorium 项目指向此仓库，请用 moonlight bind 指定",
      )
  }
}

///|
/// A failed add may have committed or lost a race to another store. Only
/// a fresh list and an independent identity check can confirm the destination.
async fn Repository::register(
  repo : Repository,
  entries : Array[Checkout],
) -> String {
  if repo.registered(entries) is Some(c) {
    return c.name
  }
  // A saved origin can match another tree after the original disappears.
  // Creating a checkout additionally requires a live, unchanged source.
  let current = from_root(repo.root) catch {
    _ =>
      raise Local(
        "找不到来源仓库，请用 moonlight ingest --repo 重新指定",
      )
  }
  guard current.key == repo.key else {
    raise Local("来源仓库已改变，请用 moonlight ingest --repo 确认")
  }
  guard valid_name(repo.name) else {
    raise Local("仓库名无效，请用 moonlight bind 指定")
  }
  let base = repo.base()
  let args = [
    "checkout",
    "add",
    repo.name,
    repo.root,
    "--base",
    base,
    "--proving",
    "proving",
  ]
  if repo.role() is Some(role) {
    args.push("--role")
    args.push(role)
  }
  let failure = try {
    ignore(factorium(args))
    "未能验证 Factorium 注册，请检查 checkout list 后重新导入"
  } catch {
    Refusal("guarded") => "Factorium 权限不足，请在主机上重新导入"
    _ => "Factorium 注册失败，请检查 origin 和权限后重新导入"
  }
  guard repo.registered(checkouts()) is Some(c) else { raise Local(failure) }
  guard c.name == repo.name && c.base == base && c.proving == "proving" else {
    raise Local(
      "Factorium 注册信息不符，请核对后用 moonlight bind 指定",
    )
  }
  c.name
}

///|
let no_source = "未确认 Git 仓库，请用 moonlight ingest --repo 指定来源"

///|
/// Older stores can name an exact local repository. Require a matching
/// Git origin basename and one identity across all local candidates.
async fn legacy(project : String, entries : Array[Checkout]) -> Repository {
  guard valid_name(project) else { raise Local(no_source) }
  let candidates : Map[String, Repository] = Map([])
  for c in entries {
    if c.repository() is Some(repo) && repo.name == project {
      candidates[repo.key] = repo
    }
  }
  if @env.get_env_var("HOME") is Some(home) && home.has_prefix("/") {
    let dir = home + "/Developments/" + project
    let found = Some(repository(dir)) catch { _ => None }
    if found is Some(repo) && repo.name == project && repo.root == dir {
      candidates[repo.key] = repo
    }
  }
  match candidates.values().to_array() {
    [repo] => repo
    [] => raise Local(no_source)
    _ =>
      raise Local(
        "多个同名仓库，请用 moonlight ingest --repo 指定来源",
      )
  }
}
