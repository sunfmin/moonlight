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
  tx.execute("INSERT OR IGNORE INTO sources(project) VALUES(?)", [Text(project)])
  let row = tx.query("SELECT origin,mode FROM sources WHERE project=?", [
      Text(project),
    ])[0]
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
    _ =>
      tx.execute("UPDATE sources SET mode='ambiguous' WHERE project=?", [
        Text(project),
      ])
  }
}
