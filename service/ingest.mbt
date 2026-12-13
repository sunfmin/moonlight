///|
/// Where a shot came from: the scenario and variant it shows, each
/// version's subject with its screen and target, and the source revision it
/// renders.
priv struct Provenance {
  scenario : String
  variant : String
  revision : String
  /// The provider's SceneState the frame was taken at, as JSON, or "" for
  /// a PNG ingested alone.
  observation : String
  /// The target its observation names, `ios/iphone`, or "".
  target : String
  /// Why it cannot stand for that target, or "" when it can.
  eligibility : String
}

///|
/// The provenance of a frame taken at `state`, a SceneState of the profile:
/// its target, and the profile's verdict on whether the frame stands for it.
/// `digest` is what the provider said the PNG's is, "" when it said none;
/// the pixel size checked is the PNG's own, never what a capture claims.
/// `latest` is the latest state known of the session.
fn assess(
  shot : Shot,
  state : Json,
  digest~ : String = "",
  latest? : Json,
  revision~ : String,
) -> Provenance {
  let observation = match state {
    Object(s) => s.get("observation").unwrap_or(Json::null())
    _ => Json::null()
  }
  let target = match observation {
    Object(o) => @review.target_key(o.get("target").unwrap_or(Json::null()))
    _ => ""
  }
  let capture : Json = {
    "state": state,
    "pixelWidth": shot.width,
    "pixelHeight": shot.height,
  }
  let verdict = @review.verify(@review.target_of_key(target), capture, latest?)
  let eligibility = if verdict == "" &&
    digest != "" &&
    digest != "sha256:" + shot.digest {
    "digest-mismatch"
  } else {
    verdict
  }
  let (scenario, variant) = match state {
    Object(s) =>
      (
        match s.get("scenario") {
          Some(String(id)) => id
          _ => ""
        },
        @review.variant_label(s.get("variant").unwrap_or(Json::null())),
      )
    _ => ("", "")
  }
  {
    scenario,
    variant,
    revision,
    observation: state.stringify(),
    target,
    eligibility,
  }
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
  width : Int32
  height : Int32
}

///|
/// The shot of `screen` when `bytes` is a PNG of bounded size, keyed by
/// its SHA-256.
fn Shot::of(screen : String, bytes : Bytes) -> Shot? {
  let image = @png.decode(bytes, max_output=134217728) catch {
    _ => return None
  }
  Some({
    screen,
    digest: @crypto.sha256(bytes).iter().map(b => b.to_hex()).join(""),
    bytes,
    width: image.width,
    height: image.height,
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
  // The state each shot's capture was taken at, or `None` for a PNG.
  let states : Array[(Json, String)?] = []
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
    // A capture the profile's Capture answered, kept as the provider gave
    // it: its PNG with the state and observation it was drawn at.
    let (bytes, state) = if path.has_suffix(".json") {
      match capture_of(bytes) {
        Some((png, state, digest)) => (png, Some((state, digest)))
        None => return invalid("\{screen} is not a capture of the profile")
      }
    } else {
      (bytes, None)
    }
    guard Shot::of(screen, bytes) is Some(shot) else {
      return invalid("invalid or oversized PNG for \{screen}")
    }
    batch.push(shot)
    states.push(state)
  }
  let source = evidence(paths, repo) catch {
    _ =>
      return invalid("expected --repo to name a Git working tree with origin")
  }
  let revision = head(if repo != "" { repo } else { paths[0] })
  let lock = store_lock(db)
  defer lock.close()
  let (versions, changed) = store.write(dry_run~, tx => {
    let versions = save(
      tx,
      project,
      batch.mapi((i, shot) => {
        match states[i] {
          Some((state, digest)) =>
            (shot, assess(shot, state, digest~, revision~))
          None =>
            (
              shot,
              {
                scenario,
                variant,
                revision,
                observation: "",
                target: "",
                eligibility: "unknown-provenance",
              },
            )
        }
      }),
    )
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
  batch : Array[(Shot, Provenance)],
) -> Array[Json] raise {
  let versions = []
  let mut submission = 0
  for item in batch {
    let ({ screen, digest, bytes, .. }, provenance) = item
    let {
      scenario,
      variant,
      revision: source,
      observation,
      target,
      eligibility,
    } = provenance
    // A subject's versions are its target's: the same pixels from another
    // host, or with less evidence, make a version of their own.
    let latest = tx.query(
      "SELECT id,revision,digest,eligibility,provenance FROM history WHERE project=? AND screen=? AND scenario=? AND variant=? AND target=? ORDER BY id DESC LIMIT 1",
      [Text(project), Text(screen), Text(scenario), Text(variant), Text(target)],
    )
    let revision = match latest {
      [row] if row.text(2) == digest &&
        row.text(3) == eligibility &&
        runtime_of(row.text(4)) == runtime_of(observation) => {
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
      Text(target),
      Text(eligibility),
    ]
    let id = tx.query(
      "INSERT INTO versions(submission,screen,revision,digest,scenario,variant,source,provenance,target,eligibility) VALUES (?,?,?,?,?,?,?,?,?,?) RETURNING id",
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

///|
/// The PNG, the state and the digest of a profile Capture's JSON, or `None`
/// when it is not one.
fn capture_of(bytes : Bytes) -> (Bytes, Json, String)? {
  let json = @json.parse(@utf8.decode(bytes)) catch { _ => return None }
  guard json is Object(c) &&
    c.get("state") is Some(Object(_) as state) &&
    c.get("image") is Some(String(image)) else {
    return None
  }
  let png = @base64.decode(image) catch { _ => return None }
  let digest = match c.get("digest") {
    Some(String(d)) => d
    _ => ""
  }
  Some((png, state, digest))
}

///|
/// The runtime a version's kept SceneState names, `null` when none: the
/// same pixels from another runtime are another version.
fn runtime_of(state : String) -> Json {
  match (@json.parse(state) catch { _ => Json::null() }) {
    Object(s) =>
      match s.get("observation") {
        Some(Object(o)) => o.get("runtime").unwrap_or(Json::null())
        _ => Json::null()
      }
    _ => Json::null()
  }
}
