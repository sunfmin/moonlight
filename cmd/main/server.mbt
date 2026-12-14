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
    Refused(faults~, ..) if store_fault(faults) is Some(fault) =>
      res.send_json(ToJson::to_json(served(fault)), status=503, headers={
        "Cache-Control": "no-store",
      })
    _ =>
      res.send_json(
        ToJson::to_json(answer),
        status=if answer is Refused(..) { declined } else { 200 },
        headers={ "Cache-Control": "no-store" },
      )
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
/// those (`Said`).
fn served(fault : @core.Fault) -> @core.Answer {
  let this = "this server is \{@core.binary} \{version}"
  match fault.code {
    StoreNewer =>
      @core.Answer::refuse(
        StoreNewer,
        "\{this}; \{fault.message}",
        "restart `\{@core.binary} serve`: a server started before the store was upgraded never reads it, and the `\{@core.binary}` installed now does",
      )
    _ =>
      @core.Answer::refuse(
        BadStore,
        "\{this}, and it cannot open, read or write its store: its terminal names the store and SQLite's reason",
        "restart `\{@core.binary} serve`; if it is refused again, run `\{@core.binary} doctor` with the same `--db`",
      )
  }
}

///|
/// What a server has said on its terminal of its store: the store's refusal,
/// once, its message as the CLI says it (the store's path among it) and the
/// server's fix, and once more when the store answers again. So
/// a server that can no longer read its store says so where it was started.
struct Said {
  mut refusal : String
}

///|
fn Said::new() -> Said {
  { refusal: "", }
}

///|
/// The line to say for the store's `answer`, when it changes what was said.
fn Said::change(self : Said, answer : @core.Answer) -> String? {
  let refusal = match answer {
    Refused(faults~, ..) if store_fault(faults) is Some(fault) =>
      "\{fault.message}: " +
      (match served(fault) {
        Refused(faults~, ..) => faults[0].fix
        _ => fault.fix
      })
    _ => ""
  }
  if refusal == self.refusal {
    return None
  }
  self.refusal = refusal
  Some(
    "\{@core.binary} serve: " +
    (if refusal == "" { "the store answers again" } else { refusal }),
  )
}

///|
/// `answer`, said on the terminal when it changes what was said.
async fn Said::heard(self : Said, answer : @core.Answer) -> @core.Answer {
  if self.change(answer) is Some(line) {
    @stdio.stderr.write(@utf8.encode(line + "\n"))
  }
  answer
}

///|
/// Serve the UI bundle and review routes
/// until `run` finishes. The caller binds
/// the listener and announces the address.
/// The app closes even if serving fails.
async fn serve(
  db : String,
  assets : Map[String, Bytes],
  providers~ : Array[@live.Provider] = [],
  said~ : Said = Said::new(),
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
            // localhost for the owner's passkey does; nothing else it may.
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
            next(req, res)
          }
        }),
      )
      ctx.add_middleware(
        @static.from_assets(assets, rewrite_trailing_slash_index=true),
      )
      let ask = (request : @core.Request) => {
        said.heard(@service.handle(request, db~))
      }
      ctx.get("/library", (_, res) => render(res, ask(Feedback)))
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
      ctx.get("/flows", (_, res) => render(res, ask(Flows)))
      ctx.get("/owner", (_, res) => render(res, ask(Owner)))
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
      if !providers.is_empty() {
        live_routes(
          ctx,
          db,
          @live.Sessions::new(providers),
          @service.SignIns::new(),
        )
      }
      ctx.get("/image/:digest", (req, res) => {
        let digest = req.params["digest"].to_owned()
        render(res, ask(Image(digest~)), declined=404)
      })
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
) -> Unit {
  let port : Int32 = @json.from_json(@json.parse(number)) catch { _ => -1 }
  guard port >= 0 && port <= 65535 else {
    return finish(@core.Answer::usage("port must be 0 to 65535"))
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
  let said = Said::new()
  serve(db, warren_assets(), providers~, said~, app => {
    @service.reconcile_all(db)
    let listener = @moonback.listen(host="127.0.0.1", port=port.to_uint16())
    let address : Json = { "url": "http://\{listener.local_addr()}" }
    @stdio.stdout.write(@utf8.encode(address.stringify() + "\n"))
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        @async.retry(FixedDelay(2000), () => @service.pump(db))
      })
      // The store, read every few seconds whether or not a page asks: a
      // newer moonlight that migrates it under this server is said on the
      // terminal at once.
      group.spawn_bg(no_wait=true, () => {
        while true {
          said.heard(@service.handle(Doctor, db~)) |> ignore
          @async.sleep(5000)
        }
      })
      app.serve(listener)
    })
  })
}
