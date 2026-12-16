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
  let observation = @review.observation_of(state)
  // The target as its session asked for it, with the environments it
  // accepts (ADR 0008); the version keeps its key.
  let asked = match observation {
    Object(o) => o.get("target").unwrap_or(Json::null())
    _ => Json::null()
  }
  let target = @review.target_key(asked)
  let capture : Json = {
    "state": state,
    "pixelWidth": shot.width,
    "pixelHeight": shot.height,
  }
  let verdict = @review.verify(asked, capture, latest?)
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
  /// Its preview, made as it is decoded to be validated (ADR 0011).
  thumbnail : Bytes
}

///|
/// The shot of `screen` when `bytes` is a PNG of bounded size, keyed by
/// its SHA-256, with its thumbnail.
fn Shot::of(screen : String, bytes : Bytes) -> Shot? {
  guard Canvas::of(bytes) is Some(canvas) else { return None }
  Some({
    screen,
    digest: sha256_hex(bytes),
    bytes,
    width: canvas.width,
    height: canvas.height,
    thumbnail: thumbnail_of(bytes, canvas),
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
  // Each shot, with the state and digest of its capture, `None` for a PNG.
  let batch : Array[(Shot, (Json, String)?)] = []
  for spec in specs {
    guard spec.find("=") is Some(at) else {
      return invalid("expected Screen=file.png")
    }
    let screen = spec[:at].trim().to_owned()
    guard screen != "" && !batch.iter().any(s => s.0.screen == screen) else {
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
      let json = @json.parse(@utf8.decode(bytes)) catch { _ => Json::null() }
      match @review.capture_parts(json) {
        Some((png, state, digest)) => (png, Some((state, digest)))
        None => return invalid("\{screen} is not a capture of the profile")
      }
    } else {
      (bytes, None)
    }
    guard Shot::of(screen, bytes) is Some(shot) else {
      return invalid("invalid or oversized PNG for \{screen}")
    }
    batch.push((shot, state))
  }
  let source = evidence(paths, repo) catch {
    _ =>
      return invalid("expected --repo to name a Git working tree with origin")
  }
  let revision = head(if repo != "" { repo } else { paths[0] })
  let lock = store_lock(db)
  defer lock.close()
  if !dry_run {
    let images = Images::beside(db)
    for item in batch {
      images.keep(item.0) catch {
        error =>
          raise @db.Failed(
            "cannot keep the image of \{item.0.screen}: \{error}",
          )
      }
    }
  }
  let (versions, changed) = store.write(dry_run~, tx => {
    let versions = save(
      tx,
      project,
      batch.map(item => {
        let (shot, state) = item
        match state {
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
    let ({ screen, digest, .. }, provenance) = item
    let {
      scenario,
      variant,
      revision: source,
      observation,
      target,
      eligibility,
    } = provenance
    // A subject's versions are its target's: the same pixels from another
    // host, or with less evidence, make a version of their own. A live
    // capture is matched only with live captures, so one between two
    // ingests of the same pixels never makes the second a new version; the
    // revision follows the subject's latest of either. A retired subject's
    // pixels drawn again make a new version, which brings it back.
    let latest = tx.query(
      "SELECT id,revision,digest,eligibility,provenance,max(revision) OVER () FROM history WHERE project=? AND screen=? AND scenario=? AND variant=? AND target=? ORDER BY (eligibility=?)=? DESC,id DESC LIMIT 1",
      [
        Text(project),
        Text(screen),
        Text(scenario),
        Text(variant),
        Text(target),
        Text(@review.live_capture),
        Int(if eligibility == @review.live_capture { 1 } else { 0 }),
      ],
    )
    let revision = match latest {
      [row] if row.text(2) == digest &&
        row.text(3) == eligibility &&
        runtime_of(row.text(4)) == runtime_of(observation) &&
        retirement(tx, Visual(project~, screen~, scenario~, variant~, target~)) ==
        "" => {
        versions.push(version(row.int(0), screen, row.int(1), digest))
        continue
      }
      [row] => row.int(5) + 1
      _ => 1
    }
    if submission == 0 {
      submission = tx.query(
        "INSERT INTO submissions(project) VALUES(?) RETURNING id",
        [Text(project)],
      )[0].int(0)
    }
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
/// The runtime a version's kept SceneState names, `null` when none: the
/// same pixels from another runtime are another version.
fn runtime_of(state : String) -> Json {
  match @review.observation_of(Json::string(state)) {
    Object(o) => o.get("runtime").unwrap_or(Json::null())
    _ => Json::null()
  }
}
