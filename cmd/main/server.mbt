///|
/// Sends `answer`: a PNG as itself, any other answer as its JSON. A refusal
/// of the request itself answers `declined` with its reason, for the owner
/// or agent to read; the store's own refusal answers 500 with no body, as
/// its message names a local path.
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
    Refused(faults~, ..) if faults
      .iter()
      .any(f => f.code is (BadStore | StoreNewer)) => res.send_void(status=500)
    _ =>
      res.send_json(
        ToJson::to_json(answer),
        status=if answer is Refused(..) { declined } else { 200 },
        headers={ "Cache-Control": "no-store" },
      )
  }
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
        render(res, ask(Library(project~, version~)))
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
      // The URL is the digest: both answers are immutable.
      ctx.get("/image/:digest", (req, res) => {
        let digest = req.params["digest"].to_owned()
        render(res, ask(Image(digest~, thumbnail=false)), declined=404)
      })
      ctx.get("/thumb/:digest", (req, res) => {
        let digest = req.params["digest"].to_owned()
        render(res, ask(Image(digest~, thumbnail=true)), declined=404)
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
  serve(db, warren_assets(), providers~, app => {
    @service.reconcile_all(db)
    let listener = @moonback.listen(host="127.0.0.1", port=port.to_uint16())
    let address : Json = { "url": "http://\{listener.local_addr()}" }
    @stdio.stdout.write(@utf8.encode(address.stringify() + "\n"))
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        @async.retry(FixedDelay(2000), () => @service.pump(db))
      })
      app.serve(listener)
    })
  })
}
