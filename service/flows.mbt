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
  /// The target the flow is bound to, `ios/iphone`, or "" for none.
  target : String
  /// That target as the ledger binds it, with the environments it accepts
  /// (ADR 0008), or `null`.
  bound : Json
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
  {
    title: text("title", flow),
    steps,
    script: text("script", ""),
    target: @review.target_key(o.get("target").unwrap_or(Json::null())),
    bound: o.get("target").unwrap_or(Json::null()),
  }
}

///|
/// Why no request or verdict can be about the flow as the ledger holds it
/// now, and what to do, or "" when one can: it is bound to a target, and its
/// last replay record names that target and a runtime that satisfies it: on
/// device of its family, or in a compatibility mode it accepts (`trot-cli
/// help ledger`). A record of another target, or of none, counts for
/// nothing, whatever its verdict (ADR 0007, 0008).
async fn replayed(root : String, flow : String, bound : Json) -> String noraise {
  let target = @review.target_key(bound)
  guard target != "" else {
    return "流程 \{flow} 没有绑定目标平台，只作历史：请用 trot-cli explore --target 绑定，并在目标平台的宿主上重放后再请求认可"
  }
  let record = @json.parse(
    @fs.read_text(root + "/qa/flows/\{flow}/replay.json"),
  ) catch {
    _ => Json::null()
  }
  match record {
    Object(r) if r.get("kind") == Some("trot-cli.replay") &&
      @review.target_key(r.get("target").unwrap_or(Json::null())) == target &&
      @review.satisfies(r.get("runtime").unwrap_or(Json::null()), bound) => ""
    _ =>
      "流程 \{flow} 最近一次重放不在\{@review.target_label(target)}的真机宿主上，只作历史：请在目标平台的宿主上用 trot-cli replay 重放后再请求认可"
  }
}

///|
/// A flow as the ledger holds it now: its steps (the route and each state on
/// it) and its script (the actions and the outcome it expects), each by its
/// SHA-256, so a change to anything else keeps the verdict; with the target
/// it is bound to, and why it can take no verdict now, or "" (`replayed`).
async fn flow_now(
  root : String,
  flow : String,
) -> (Current, String, String) raise Declined {
  guard root != "" &&
    flow != "" &&
    flow
    .iter()
    .all(c => (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-') else {
    raise Declined("找不到项目的 trot-cli 流程")
  }
  let { steps, script: path, target, bound, .. } = definition(root, flow)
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
  let current : Current = {
    covers: {
      "steps": hex(@crypto.sha256(@utf8.encode(Json::array(steps).stringify()))),
      "script": script,
    },
    source: head(root),
  }
  (current, target, replayed(root, flow, bound))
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
/// title, steps and target, and why it can take no verdict, or "", for the
/// browser to show beside its screens.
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
      let { title, steps, target, bound, .. } = definition(root, flow) catch {
        _ => continue
      }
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
        "target": target,
        "superseded": replayed(root, flow, bound),
        "steps": steps,
      })
    }
  }
  { "flows": list }
}
