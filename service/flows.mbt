///|
/// A flow's definition, `qa/flows/<flow>/flow.json` of the project's
/// repository, as `trot-cli help ledger` describes it: read where it lives,
/// never copied into the store (ADR 0003).
priv struct Definition {
  title : String
  /// The route and each state on it.
  steps : Array[Json]
  /// The replay script's path in the repository, or "".
  script : String
}

///|
async fn definition(root : String, flow : String) -> Definition raise Declined {
  let text = @fs.read_text(root + "/qa/flows/\{flow}/flow.json") catch {
    _ => raise Declined("找不到流程 \{flow}")
  }
  let json = @json.parse(text) catch {
    _ => raise Declined("流程 \{flow} 不是 JSON")
  }
  guard json is Object(o) &&
    o.get("kind") == Some("trot-cli.flow") &&
    o.get("version") == Some(1) &&
    o.get("steps") is Some(Array(steps)) else {
    raise Declined("流程 \{flow} 不是 trot-cli 的格式")
  }
  let text = (key : String, default : String) => {
    match o.get(key) {
      Some(String(value)) => value
      _ => default
    }
  }
  { title: text("title", flow), steps, script: text("script", ""), }
}

///|
/// A flow as the ledger holds it now: its steps (the route and each state on
/// it) and its script (the actions and the outcome it expects), each by its
/// SHA-256, so a change to anything else keeps the verdict.
async fn flow_now(root : String, flow : String) -> Current raise Declined {
  guard root != "" &&
    flow != "" &&
    flow
    .iter()
    .all(c => (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-') else {
    raise Declined("找不到项目的 trot-cli 流程")
  }
  let { steps, script: path, .. } = definition(root, flow)
  let script = match path {
    "" => ""
    path if !path.contains("..") =>
      hex(
        @crypto.sha256(
          @fs.read_binary(root + "/" + path) catch {
            _ => raise Declined("找不到流程 \{flow} 的脚本")
          },
        ),
      )
    _ => ""
  }
  {
    covers: {
      "steps": hex(@crypto.sha256(@utf8.encode(Json::array(steps).stringify()))),
      "script": script,
    },
    source: head(root),
  }
}

///|
/// Where a project's flows live: the root of its source repository.
fn root_of(tx : @db.Tx, project : String) -> String raise {
  match tx.query("SELECT root FROM sources WHERE project=?", [Text(project)]) {
    [row] => row.text(0)
    _ => ""
  }
}

///|
/// Every flow of every project whose source repository is known, with its
/// title and steps, for the browser to show beside its screens.
pub async fn flows(db : String) -> Json raise @db.StoreError {
  let store = @db.open(db, migrations=@core.migrations)
  defer store.close()
  let roots = store.read(tx => {
    tx
    .query("SELECT project,root FROM sources WHERE root<>'' ORDER BY project", [])
    .map(row => (row.text(0), row.text(1)))
  })
  let list : Array[Json] = []
  for item in roots {
    let (project, root) = item
    let names = @fs.readdir(root + "/qa/flows", sort=true) catch {
      _ => continue
    }
    for flow in names {
      let { title, steps, .. } = definition(root, flow) catch { _ => continue }
      let steps = steps.map(step => {
        let field = (key : String) => {
          match step {
            Object(s) if s.get(key) is Some(String(v)) => Json::string(v)
            _ => Json::string("")
          }
        }
        let json : Json = {
          "name": field("name"),
          "description": field("description"),
          "screen": field("screen"),
          "state": field("state"),
        }
        json
      })
      list.push({
        "project": project,
        "flow": flow,
        "title": title,
        "steps": steps,
      })
    }
  }
  { "flows": list }
}
