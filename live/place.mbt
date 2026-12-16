///|
/// `named` among the `choices`, each a name and how a refusal lists it; the
/// only one there is for "". Fails naming them all.
fn chosen(
  kind : String,
  named : String,
  choices : Array[(String, String)],
  whose : String,
) -> String raise Failed {
  match choices {
    [(only, _)] if named == "" => only
    _ if choices.iter().any(c => c.0 == named) => named
    _ => {
      let wrong = if named == "" {
        "\{whose} has no single \{kind} to take: name one"
      } else {
        "\{whose} has no \{kind} `\{named}`"
      }
      raise Failed(
        code="invalid argument",
        reason="no-" + kind,
        message="\{wrong}. It has: \{choices.map(c => c.1).join(", ")}",
      )
    }
  }
}

///|
/// The place of 现场 these names lead to, each as its provider has it: the
/// app by its name or id, the target by its key, the scenario by its id, the
/// variant by its id or its label; "" takes the only one there is. One that
/// no provider has is refused with those it has. Scenes are listed only to a
/// session, so one is opened and closed (ADR 0019).
pub async fn Sessions::place(
  self : Sessions,
  app~ : String,
  target~ : String,
  scenario~ : String,
  variant~ : String,
) -> @wire.Place raise Failed {
  let all = self.apps()
  let refused = (message : String) => {
    Failed(code="invalid argument", reason="no-app", message~)
  }
  let found = match all.filter(a => a.id == app) {
    [] => all.filter(a => a.project == app)
    exact => exact
  }
  let running = match found {
    [one] => one
    [] if all.is_empty() =>
      raise Failed(
        code="unreachable",
        reason="no-provider",
        message="no app is registered here",
      )
    [] =>
      raise refused(
        "no app `\{app}` is registered here. There are: \{all.map(a => a.name).join(", ")}",
      )
    several =>
      raise refused(
        "several apps are called `\{app}`: name one by its id. They are: \{several.map(a => a.id).join(", ")}",
      )
  }
  // What the page offers: compatibility mode among it (ADR 0008).
  let rows = targets_of(running.name, running.runtimes(self.runtimes()), [
    "compatibility",
  ]).filter_map(row => {
    guard row is Object({ "available": True, "key": String(key), .. } as r) else {
      None
    }
    Some((key, r.get("target").unwrap_or(Json::null())))
  })
  let target = chosen("target", target, rows.map(r => (r.0, r.0)), running.name)
  let session = self.open(
    Agent,
    app=running.id,
    target=rows
      .iter()
      .find_first(r => r.0 == target)
      .map(r => r.1)
      .unwrap_or(Json::null()),
  )
  defer (@async.protect_from_cancel(() => self.close(session)) catch {
    _ => ()
  })
  // A provider may say which app it shows only to a session.
  let id = session.app.map(a => a.id()).unwrap_or(running.id)
  guard @wire.lasting(id) else {
    raise refused(
      "the provider of `\{app}` names neither its app nor its package: its link would end with it",
    )
  }
  let variants = @wire.variants_of(self.scenarios(session))
  let scenarios : Map[String, String] = Map([])
  for v in variants {
    scenarios[v.scenario] = if v.title == "" {
      v.scenario
    } else {
      "\{v.scenario} (\{v.title})"
    }
  }
  let scenario = chosen(
    "scenario",
    scenario,
    scenarios.to_array(),
    running.name,
  )
  let labels = variants
    .filter(v => v.scenario == scenario)
    .map(v => (@review.variant_key(v.variant), @review.variant_label(v.variant)))
  let variant = match labels.iter().find_first(l => l.1 == variant) {
    Some(l) => l.0
    None =>
      chosen(
        "variant",
        variant,
        labels.map(l => (l.0, l.0)),
        "\{running.name}'s `\{scenario}`",
      )
  }
  { app: id, target, scenario, variant, }
}
