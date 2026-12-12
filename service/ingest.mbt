///|
priv struct Shot {
  screen : String
  digest : String
  bytes : Bytes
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
  project : String,
  specs : FixedArray[String],
  dry_run : Bool,
) -> @core.Answer raise @db.StoreError {
  guard project.trim() != "" && specs.length() > 0 else {
    return invalid("missing project or shots")
  }
  let batch : Array[Shot] = []
  for spec in specs {
    guard spec.find("=") is Some(at) else {
      return invalid("expected Screen=file.png")
    }
    let screen = spec[:at].trim().to_owned()
    guard screen != "" && !batch.iter().any(s => s.screen == screen) else {
      return invalid("empty or repeated screen name")
    }
    let bytes = @fs.read_binary(spec[at + 1:]) catch {
      _ => return invalid("cannot read \{screen}")
    }
    (@png.decode(bytes, max_output=134217728) |> ignore) catch {
      _ => return invalid("invalid or oversized PNG for \{screen}")
    }
    let digest = @crypto.sha256(bytes).iter().map(b => b.to_hex()).join("")
    batch.push({ screen, digest, bytes, })
  }
  let (versions, changed) = store.write(dry_run~, tx => save(tx, project, batch))
  let receipt : Json = {
    "project": project,
    "versions": versions,
    "changed": changed,
  }
  Receipt(body=receipt.stringify())
}

///|
fn save(
  tx : @db.Tx,
  project : String,
  batch : Array[Shot],
) -> Array[Json] raise {
  let versions = []
  let mut submission = 0
  for shot in batch {
    let { screen, digest, bytes, } = shot
    let latest = tx.query(
      "SELECT id,revision,digest FROM history WHERE project=? AND screen=? ORDER BY id DESC LIMIT 1",
      [Text(project), Text(screen)],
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
    ]
    let id = tx.query(
      "INSERT INTO versions(submission,screen,revision,digest) VALUES (?,?,?,?) RETURNING id",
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
