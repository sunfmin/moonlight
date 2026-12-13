///|
/// Where a batch came from: the scenario and variant its shots show, each
/// version's subject with its screen, and the source revision they render.
priv struct Provenance {
  scenario : String
  variant : String
  revision : String
  /// The provider's observation a captured frame was taken at, as JSON, or
  /// "" for an ingested file.
  observation : String
}

///|
/// The commit checked out where `path` is, or "" outside Git.
async fn head(path : String) -> String noraise {
  try {
    let dir = if @fs.kind(path) is Directory {
      path
    } else {
      path.rev_before("/").map(d => d.to_owned()).unwrap_or(".")
    }
    git(dir, ["rev-parse", "HEAD"])
  } catch {
    _ => ""
  }
}

///|
priv struct Shot {
  screen : String
  digest : String
  bytes : Bytes
}

///|
/// The shot of `screen` when `bytes` is a PNG of bounded size, keyed by
/// its SHA-256.
fn Shot::of(screen : String, bytes : Bytes) -> Shot? {
  (@png.decode(bytes, max_output=134217728) |> ignore) catch {
    _ => return None
  }
  Some({
    screen,
    digest: @crypto.sha256(bytes).iter().map(b => b.to_hex()).join(""),
    bytes,
  })
}

///|
fn invalid(why : String) -> @core.Answer {
  @core.Answer::refuse(
    InvalidShot,
    why,
    "use a project name and one --shot Screen=file.png per distinct screen",
  )
}

///|
async fn ingest(
  store : @db.Store,
  db : String,
  project : String,
  specs : FixedArray[String],
  dry_run : Bool,
  repo : String,
  scenario~ : String,
  variant~ : String,
) -> @core.Answer raise @db.StoreError {
  guard project.trim() != "" && specs.length() > 0 else {
    return invalid("missing project or shots")
  }
  let paths = []
  let batch : Array[Shot] = []
  for spec in specs {
    guard spec.find("=") is Some(at) else {
      return invalid("expected Screen=file.png")
    }
    let screen = spec[:at].trim().to_owned()
    guard screen != "" && !batch.iter().any(s => s.screen == screen) else {
      return invalid("empty or repeated screen name")
    }
    let path = @fs.realpath(spec[at + 1:]) catch {
      _ => return invalid("cannot read PNG")
    }
    paths.push(path)
    let bytes = @fs.read_binary(path) catch {
      _ => return invalid("cannot read \{screen}")
    }
    guard Shot::of(screen, bytes) is Some(shot) else {
      return invalid("invalid or oversized PNG for \{screen}")
    }
    batch.push(shot)
  }
  let source = evidence(paths, repo) catch {
    _ =>
      return invalid("expected --repo to name a Git working tree with origin")
  }
  let revision = head(if repo != "" { repo } else { paths[0] })
  let lock = store_lock(db)
  defer lock.close()
  let (versions, changed) = store.write(dry_run~, tx => {
    let versions = save(tx, project, batch, {
      scenario,
      variant,
      revision,
      observation: "",
    })
    if !dry_run {
      remember(tx, project, source, repo != "")
    }
    versions
  })
  if !dry_run {
    reconcile(store, project)
  }
  let (checkout, reason) = if dry_run {
    ("", "dry run")
  } else {
    store.read(tx => destination(tx, project))
  }
  let receipt : Json = {
    "project": project,
    "versions": versions,
    "checkout": checkout,
    "reason": reason,
    "changed": changed,
  }
  Receipt(body=receipt.stringify())
}

///|
fn save(
  tx : @db.Tx,
  project : String,
  batch : Array[Shot],
  provenance : Provenance,
) -> Array[Json] raise {
  let { scenario, variant, revision: source, observation, } = provenance
  let versions = []
  let mut submission = 0
  for shot in batch {
    let { screen, digest, bytes, } = shot
    let latest = tx.query(
      "SELECT id,revision,digest FROM history WHERE project=? AND screen=? AND scenario=? AND variant=? ORDER BY id DESC LIMIT 1",
      [Text(project), Text(screen), Text(scenario), Text(variant)],
    )
    let revision = match latest {
      [row] if row.text(2) == digest => {
        versions.push(version(row.int(0), screen, row.int(1), digest))
        continue
      }
      [row] => row.int(1) + 1
      _ => 1
    }
    if submission == 0 {
      submission = tx.query(
        "INSERT INTO submissions(project) VALUES(?) RETURNING id",
        [Text(project)],
      )[0].int(0)
    }
    tx.execute("INSERT OR IGNORE INTO images VALUES (?,?)", [
      Text(digest),
      Blob(bytes),
    ])
    let fields : Array[@moondb.Value] = [
      Int(submission),
      Text(screen),
      Int(revision),
      Text(digest),
      Text(scenario),
      Text(variant),
      Text(source),
      Text(observation),
    ]
    let id = tx.query(
      "INSERT INTO versions(submission,screen,revision,digest,scenario,variant,source,provenance) VALUES (?,?,?,?,?,?,?,?) RETURNING id",
      fields,
    )[0].int(0)
    let added = version(id, screen, revision, digest)
    tx.change(
      kind="version",
      id=id.to_string(),
      from=None,
      to=Some({ "project": project, "version": added }),
    )
    versions.push(added)
  }
  versions
}

///|
fn version(
  id : Int32,
  screen : String,
  revision : Int32,
  digest : String,
) -> Json {
  { "id": id, "screen": screen, "revision": revision, "digest": digest }
}
