///|
/// Native store errors include local paths. Keep them off the review routes.
async fn reply(
  res : @moonback.Responder,
  answer : @core.Answer,
  failure : Int32,
) -> Unit {
  if answer is Refused(..) {
    return res.send_void(status=failure)
  }
  res.send_json(ToJson::to_json(answer), headers={ "Cache-Control": "no-store" })
}

///|
/// An owner's refusal says why, for the owner to read: it names no path.
async fn owner_reply(res : @moonback.Responder, answer : @core.Answer) -> Unit {
  let status = if answer is Refused(..) { 409 } else { 200 }
  res.send_json(ToJson::to_json(answer), status~, headers={
    "Cache-Control": "no-store",
  })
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
      ctx.get("/library", (_, res) => {
        reply(res, @service.handle(Feedback, db~), 500)
      })
      ctx.post("/review", (req, res) => {
        guard req.headers.get("x-moonlight") == Some("review") else {
          return res.send_void(status=403)
        }
        let body = req.body.json() catch {
          _ => return res.send_void(status=400)
        }
        reply(res, @service.review(db, body), 400)
      })
      ctx.get("/verdicts", (_, res) => reply(res, @service.verdicts(db), 500))
      ctx.get("/flows", (_, res) => {
        let flows = @service.flows(db) catch {
          _ => return res.send_void(status=500)
        }
        res.send_json(flows, headers={ "Cache-Control": "no-store" })
      })
      ctx.get("/owner", (_, res) => {
        let state = @service.owner_state(db) catch {
          _ => return res.send_void(status=500)
        }
        res.send_json(state, headers={ "Cache-Control": "no-store" })
      })
      // The owner's ceremonies: enroll once, then propose a verdict and post
      // it signed by the passkey. Nothing else here records a verdict.
      let owner = (path : String, action : async (String, Json) -> @core.Answer) => {
        ctx.post(path, (req, res) => {
          guard req.headers.get("x-moonlight") == Some("owner") else {
            return res.send_void(status=403)
          }
          let body = req.body.json() catch {
            _ => return res.send_void(status=400)
          }
          owner_reply(res, action(db, body))
        })
      }
      owner("/owner", @service.enroll)
      owner("/verdict/propose", @service.propose)
      owner("/verdict", @service.decide)
      if !providers.is_empty() {
        live_routes(
          ctx,
          db,
          @live.Sessions::new(providers),
          @service.SignIns::new(),
        )
      }
      ctx.get("/image/:digest", (req, res) => {
        guard @service.image(db, req.params["digest"].to_owned()) is Some(png) else {
          return res.send_void(status=404)
        }
        let writer = res.respond(headers={
          "Content-Type": "image/png",
          "Cache-Control": "private, max-age=31536000, immutable",
        })
        writer.write(png)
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
