///|
/// Sends `answer`: a PNG as itself, any other answer as its JSON. A refusal
/// of the request itself answers `declined` with its reason, for the owner
/// or agent to read; the store's own refusal answers 503 as this server
/// says it (`served`), never naming a local path.
async fn render(
  res : @moonback.Responder,
  answer : @core.Answer,
  declined~ : Int32 = 409,
) -> Unit {
  match answer {
    Image(png~) => {
      let writer = res.respond(headers={
        "Content-Type": "image/png",
        "Cache-Control": "private, max-age=31536000, immutable",
      })
      writer.write(png)
    }
    Refused(faults~, ..) if store_fault(faults).map(served)
      is Some({ code, message, fix, }) =>
      res.send_json(
        ToJson::to_json(@core.Answer::refuse(code, message, fix)),
        status=503,
        headers={ "Cache-Control": "no-store" },
      )
    _ =>
      res.send_json(
        ToJson::to_json(answer),
        status=if answer is Refused(..) { declined } else { 200 },
        headers={ "Cache-Control": "no-store" },
      )
  }
}

///|
/// Sends `answer` to a read the studio polls, under its content's hash, so
/// an answer the browser already holds costs a 304 and no body (ADR 0014).
/// The hash is of the answer, not the store's cursor: flows are read from
/// their repositories, and a delivery's progress records no change.
async fn render_polled(
  req : @moonback.Request,
  res : @moonback.Responder,
  answer : @core.Answer,
) -> Unit {
  guard !(answer is Refused(..)) else { return render(res, answer) }
  let json = ToJson::to_json(answer)
  let hash = @crypto.sha256(@utf8.encode(json.stringify()))
  let tag = "\"\{hash.iter().map(b => b.to_hex()).join("")}\""
  let headers = { "Cache-Control": "private, no-cache", "ETag": tag }
  if req.headers.get("if-none-match") == Some(tag) {
    res.send_void(status=304, headers~)
  } else {
    res.send_json(json, headers~)
  }
}

///|
/// The store's own refusal among `faults`, if any: the store cannot be read,
/// or has moved past this binary.
fn store_fault(faults : FixedArray[@core.Fault]) -> @core.Fault? {
  faults.iter().find_first(f => f.code is (BadStore | StoreNewer))
}

///|
/// The store's refusal `fault`, as a server says it to a browser: which
/// moonlight this server is, and that a restart is the fix, since a server
/// started before the store was upgraded never reads it again. Never the
/// store's path, nor SQLite's reason, which may name one: its terminal says
/// those (`say`).
fn served(fault : @core.Fault) -> @core.Fault {
  let this = "this server is \{@core.binary} \{version}"
  {
    code: fault.code,
    message: if fault.code is StoreNewer {
      "\{this}; \{fault.message}"
    } else {
      "\{this}, and it cannot open, read or write its store: its terminal names the store and SQLite's reason"
    },
    fix: "restart `\{@core.binary} serve`: a server started before the store was upgraded never reads it; if it is refused again, run `\{@core.binary} doctor` with the same `--db`",
  }
}

///|
/// The line a server says on its terminal for the store's `answer`, when it
/// changes what it said last (`said`): the store's refusal once, its message
/// as the CLI says it (the store's path among it) and the server's fix, and
/// once more when the store answers again. So a server that can no longer
/// read its store says so where it was started.
fn say(said : Ref[String], answer : @core.Answer) -> String? {
  let refusal = match answer {
    Refused(faults~, ..) if store_fault(faults) is Some(fault) =>
      "\{fault.message}: \{served(fault).fix}"
    _ => ""
  }
  guard refusal != said.val else { None }
  said.val = refusal
  let line = if refusal == "" { "the store answers again" } else { refusal }
  Some("\{@core.binary} serve: \{line}")
}

///|
/// Serve the UI bundle and review routes
/// until `run` finishes. The caller binds
/// the listener and announces the address.
/// The app closes even if serving fails.
async fn serve(
  db : String,
  assets : Map[String, Bytes],
  sessions~ : @live.Sessions = @live.Sessions::new([]),
  run : async (@moonback.App) -> Unit,
) -> Unit {
  guard !assets.is_empty() else {
    let hint = "run the bundled executable from packaging/release.sh dry"
    return finish(@core.Answer::usage(hint))
  }
  try {
    let app = @moonback.App(ctx => {
      ctx.add_middleware(
        @moonback.Middleware(next => {
          (req, res) => {
            let host = req.headers.get("host").unwrap_or("")
            // A page of another origin may not write, even same-site.
            let origin = req.headers.get("origin")
            // A link from another site may open the page, as the move to
            // localhost below does; nothing else it may.
            let opens = req.meth is Get &&
              req.headers.get("sec-fetch-mode") == Some("navigate") &&
              req.headers.get("sec-fetch-dest") == Some("document")
            guard (
                host.has_prefix("127.0.0.1:") || host.has_prefix("localhost:")
              ) &&
              (opens || req.headers.get("sec-fetch-site") != Some("cross-site")) &&
              (
                origin is None ||
                origin.map(o => o.to_owned()) == Some("http://\{host}")
              ) else {
              return res.send_void(status=403)
            }
            // The owner's passkey is of localhost, so a page is opened
            // there alone; the browser carries the fragment over. An
            // agent's calls stay where they were sent (ADR 0017).
            if host.strip_prefix("127.0.0.1:") is Some(port) &&
              req.meth is Get &&
              (opens || req.path is ("/" | "/index.html")) {
              let query = req.search.map(q => "?\{q}").unwrap_or("")
              return res.send_void(status=302, headers={
                "Location": "http://localhost:\{port}\{req.path}\{query}",
                "Cache-Control": "no-store",
              })
            }
            next(req, res)
          }
        }),
      )
      ctx.add_middleware(
        @static.from_assets(assets, rewrite_trailing_slash_index=true),
      )
      let ask = (request : @core.Request) => @service.handle(request, db~)
      // The overview, or with `project` or `version` one project's versions:
      // the studio never reads every version at once (ADR 0011).
      ctx.get("/library", (req, res) => {
        let query = req.query()
        let version : Int32 = @json.from_json(
          @json.parse(query.get("version").unwrap_or("0")),
        ) catch {
          _ => return res.send_void(status=400)
        }
        let project = query.get("project").unwrap_or("")
        render_polled(req, res, ask(Library(project~, version~)))
      })
      ctx.post("/review", (req, res) => {
        guard req.headers.get("x-moonlight") == Some("review") else {
          return res.send_void(status=403)
        }
        let body = req.body.json() catch {
          _ => return res.send_void(status=400)
        }
        render(res, ask(Review(edit=body.stringify())), declined=400)
      })
      ctx.get("/verdicts", (_, res) => render(res, ask(Verdicts)))
      ctx.get("/flows", (req, res) => render_polled(req, res, ask(Flows)))
      ctx.get("/owner", (req, res) => render_polled(req, res, ask(Owner)))
      // The owner's ceremonies: enroll once, then propose a verdict and post
      // it signed by the passkey. Nothing else here records a verdict.
      let owner = (path : String, request : (String) -> @core.Request) => {
        ctx.post(path, (req, res) => {
          guard req.headers.get("x-moonlight") == Some("owner") else {
            return res.send_void(status=403)
          }
          let body = req.body.json() catch {
            _ => return res.send_void(status=400)
          }
          render(res, ask(request(body.stringify())))
        })
      }
      owner("/owner", registration => Enroll(registration~))
      owner("/verdict/propose", proposal => Propose(proposal~))
      owner("/verdict", verdict => Decide(verdict~))
      // The owner's decisions wait here, each made alone, until one press
      // signs those the page lists (ADR 0005).
      ctx.get("/pending", (req, res) => render_polled(req, res, ask(Pending)))
      owner("/pending", choice => Pend(choice~))
      owner("/pending/remove", body => {
        let id = match (@json.parse(body) catch { _ => Json::null() }) {
          Object(o) if o.get("id") is Some(Number(n, ..)) => n.to_int()
          _ => 0
        }
        Unpend(id~)
      })
      live_routes(ctx, db, sessions, @service.SignIns::new())
      // The URL is the digest: both answers are immutable.
      for route in [("/image/:digest", false), ("/thumb/:digest", true)] {
        let (path, thumbnail) = route
        ctx.get(path, (req, res) => {
          let digest = req.params["digest"].to_owned()
          render(res, ask(Image(digest~, thumbnail~)), declined=404)
        })
      }
    })
    defer app.close()
    run(app)
  } catch {
    error => finish(@core.Answer::usage("cannot serve: \{error}"))
  }
}

///|
async fn serve_command(
  db : String,
  number : String,
  urls : Array[String],
  discover~ : Bool,
  until_upgraded~ : Bool,
) -> Unit {
  let port : Int32 = @json.from_json(@json.parse(number)) catch { _ => -1 }
  guard port >= 0 && port <= 65535 else {
    return finish(@core.Answer::usage("port must be 0 to 65535"))
  }
  // A store it cannot read refuses the start, as any command would say it,
  // rather than a server that answers nothing.
  let checked = @service.handle(Doctor, db~)
  if checked is Refused(..) {
    return finish(checked)
  }
  let providers = []
  for url in urls {
    if url != "" {
      providers.push(
        @live.Provider::new(url) catch {
          Failed(message~, ..) => return finish(@core.Answer::usage(message))
        },
      )
    }
  }
  let sessions = @live.Sessions::new(providers)
  let registry = @live.registry(@env.get_env_vars())
  serve(db, warren_assets(), sessions~, app => {
    @service.reconcile_all(db)
    // Whoever reads the address finds the providers that already run.
    if discover {
      sessions.discover(registry)
    }
    let listener = @moonback.listen(host="127.0.0.1", port=port.to_uint16()) catch {
      error => {
        guard @launchd.holders(port) is [holder, ..] else { raise error }
        let { finding, fix, } = holder.found(port)
        return finish(@core.Answer::refuse(Usage, finding, fix))
      }
    }
    // The owner's address: the passkey is of localhost.
    let address : Json = {
      "url": "http://\{listener.local_addr()}".replace(
        old="127.0.0.1",
        new="localhost",
      ),
    }
    @stdio.stdout.write(@utf8.encode(address.stringify() + "\n"))
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        @async.retry(FixedDelay(2000), () => @service.pump(db))
      })
      group.spawn_bg(no_wait=true, () => {
        watch_store(db, line => @stdio.stderr.write(@utf8.encode(line + "\n")))
      })
      if discover {
        group.spawn_bg(no_wait=true, () => {
          while true {
            @async.sleep(2000)
            sessions.discover(registry)
          }
        })
      }
      // Its end is the swap: launchd starts the version now installed.
      if until_upgraded {
        group.spawn_bg(no_wait=true, () => {
          let next = @launchd.upgraded(
            @launchd.started(@env.args()[0], @env.get_env_vars()),
            running="\{@core.binary} \{version}",
          )
          @stdio.stderr.write(
            @utf8.encode(
              "\{@core.binary} serve: \{version} ends, as \{next} is installed\n",
            ),
          )
          group.return_immediately()
        })
      }
      app.serve(listener)
    })
  })
}

///|
/// What `doctor` finds: the store's refusal, else what keeps the service
/// from its address, which is of the default store alone.
async fn checked(db : String) -> @core.Answer {
  let store = @service.handle(Doctor, db~)
  guard store is Doctor(findings~) && db == default_store() else {
    return store
  }
  Doctor(
    findings=FixedArray::from_array(
      [..findings, ..@launchd.findings(@env.get_env_vars())],
    ),
  )
}

///|
/// The store the service serves: where this user's is with no `--db` and
/// no `MOONLIGHT_DB`.
fn default_store() -> String {
  @db.path("", name=@core.binary, env=@env.get_env_vars())
}

///|
/// Answers `moonlight service <verb>`.
async fn service_command(db : String, verb : String) -> @core.Answer {
  let env = @env.get_env_vars()
  let program = @env.args()[0]
  match verb {
    "show" => @launchd.show(env, program)
    "remove" => @launchd.remove(env)
    _ if db != default_store() =>
      @core.Answer::usage(
        "the service serves the default store alone, \{default_store()}: leave out --db and MOONLIGHT_DB, or run `\{@core.binary} serve --db \{db} --port 0` for that one",
      )
    _ => @launchd.install(env, program)
  }
}

///|
/// Read the store every `interval` ms whether or not a page asks, and hand
/// `sink` each change of its refusal: a newer moonlight that migrates it
/// under this server is said on the terminal at once. Runs until cancelled.
async fn watch_store(
  db : String,
  sink : async (String) -> Unit,
  interval~ : Int32 = 5000,
) -> Unit {
  let said = Ref("")
  while true {
    if say(said, @service.handle(Doctor, db~)) is Some(line) {
      sink(line)
    }
    @async.sleep(interval)
  }
}
