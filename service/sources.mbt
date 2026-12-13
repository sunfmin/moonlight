///|
/// Serialize discovery, overrides and the first pin across processes. Never
/// hold a SQLite transaction while invoking another program.
async fn store_lock(
  db : String,
  suffix~ : String = ".sources",
) -> @fs.File raise @db.StoreError {
  try {
    let file = @fs.open(
      @fs.realpath(db) + suffix,
      mode=ReadWrite,
      create_mode=OpenOrCreate,
      permission=0o600,
    )
    errdefer file.close()
    while !file.try_lock(Exclusive) {
      @async.sleep(25)
    }
    file
  } catch {
    _ => raise @db.Failed("cannot lock store")
  }
}

///|
priv enum Evidence {
  Unknown
  Found(Repository)
  Ambiguous
}

///|
async fn evidence(paths : Array[String], explicit : String) -> Evidence {
  if explicit != "" {
    return Found(repository(@fs.realpath(explicit)))
  }
  let origins : Map[String, Evidence] = Map([])
  let dirs : Map[String, Bool] = Map([])
  for path in paths {
    if path.rev_before("/") is Some(dir) && dir != "" {
      dirs[dir.to_owned()] = true
    } else {
      origins[""] = Unknown
    }
  }
  for dir in dirs.keys() {
    let repo = repository(dir) catch {
      _ => {
        origins[""] = Unknown
        continue
      }
    }
    origins[repo.key] = Found(repo)
  }
  match origins.values().to_array() {
    [one] => one
    _ => Ambiguous
  }
}

///|
fn remember(
  tx : @db.Tx,
  project : String,
  evidence : Evidence,
  explicit : Bool,
) -> Unit raise {
  tx.execute("INSERT OR IGNORE INTO sources(project,reason) VALUES(?,?)", [
    Text(project),
    Text(no_source),
  ])
  let row = tx.query("SELECT origin,mode FROM sources WHERE project=?", [
      Text(project),
    ])[0]
  if row.text(1) is ("manual" | "off") {
    // A binding the owner chose stays, and `reconcile` registers nothing
    // for it; an explicit --repo still says where the flows live.
    if explicit && evidence is Found(repo) {
      tx.execute("UPDATE sources SET root=?,origin=? WHERE project=?", [
        Text(repo.root),
        Text(repo.key),
        Text(project),
      ])
    }
    return
  }
  match evidence {
    Unknown => ()
    Found(repo) if explicit ||
      (
        row.text(1) != "ambiguous" &&
        (row.text(0) == "" || row.text(0) == repo.key)
      ) =>
      tx.execute(
        "UPDATE sources SET root=?,origin=?,mode='auto' WHERE project=?",
        [Text(repo.root), Text(repo.key), Text(project)],
      )
    _ => {
      tx.execute("UPDATE sources SET mode='ambiguous' WHERE project=?", [
        Text(project),
      ])
      route(
        tx, project, "", "来源仓库不一致，请用 moonlight ingest --repo 确认",
      )
    }
  }
}

///|
fn destination(tx : @db.Tx, project : String) -> (String, String) raise {
  let row = tx.query(
      "SELECT coalesce(checkout,''),reason FROM sources LEFT JOIN bindings USING(project) WHERE project=?",
      [Text(project)],
    )[0]
  (row.text(0), row.text(1))
}

///|
fn route(
  tx : @db.Tx,
  project : String,
  checkout : String,
  reason : String,
) -> Unit raise {
  let (old, why) = destination(tx, project)
  if old != checkout {
    if checkout == "" {
      tx.execute("DELETE FROM bindings WHERE project=?", [Text(project)])
    } else {
      tx.execute("INSERT OR REPLACE INTO bindings VALUES(?,?)", [
        Text(project),
        Text(checkout),
      ])
    }
    tx.change(
      kind="binding",
      id=project,
      from=if old == "" { None } else { Some(Json::string(old)) },
      to=if checkout == "" { None } else { Some(Json::string(checkout)) },
    )
  }
  if why != reason {
    tx.execute("UPDATE sources SET reason=? WHERE project=?", [
      Text(reason),
      Text(project),
    ])
    tx.change(
      kind="destination",
      id=project,
      from=Some(Json::string(why)),
      to=Some(Json::string(reason)),
    )
  }
}

///|
async fn reconcile(
  store : @db.Store,
  project : String,
) -> Unit raise @db.StoreError {
  let rows = store.read(tx => {
    tx.query(
      "SELECT root,origin,mode FROM sources WHERE project=? AND mode IN ('auto','legacy')",
      [Text(project)],
    )
  })
  guard rows is [row] else { return }
  let mut source = Unknown
  let (name, reason) = try {
    let old = row.text(2) == "legacy"
    if !old && row.text(0) == "" {
      return
    }
    let entries = checkouts()
    let repo = if old {
      let repo = legacy(project, entries)
      source = Found(repo)
      repo
    } else {
      Repository::new(row.text(0), row.text(1))
    }
    (repo.register(entries), "")
  } catch {
    Local(why) => ("", why)
    Unavailable =>
      (
        "", "Factorium 命令不可用或超时，请检查安装后重启服务",
      )
    Refusal("guarded") =>
      ("", "Factorium 权限不足，请在主机上重新导入")
    _ =>
      (
        "", "无法读取 Factorium checkout list，请检查服务后重新导入",
      )
  }
  store.write(dry_run=false, tx => {
    if source is Found(_) {
      remember(tx, project, source, false)
    }
    route(tx, project, name, reason)
  })
  |> ignore
}

///|
pub async fn reconcile_all(db : String) -> Unit {
  let store = @db.open(db, migrations=@core.migrations)
  defer store.close()
  let lock = store_lock(db)
  defer lock.close()
  for
    row in store.read(tx => {
      tx.query("SELECT project FROM sources WHERE mode IN ('auto','legacy')", [])
    }) {
    reconcile(store, row.text(0))
  }
}
