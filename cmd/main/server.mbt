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
/// Serve the UI bundle and review routes
/// until `run` finishes. The caller binds
/// the listener and announces the address.
/// The app closes even if serving fails.
async fn serve(
  db : String,
  assets : Map[String, Bytes],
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
            guard (
                host.has_prefix("127.0.0.1:") || host.has_prefix("localhost:")
              ) &&
              req.headers.get("sec-fetch-site") != Some("cross-site") else {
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
async fn serve_command(db : String, number : String) -> Unit {
  let port : Int32 = @json.from_json(@json.parse(number)) catch { _ => -1 }
  guard port >= 0 && port <= 65535 else {
    return finish(@core.Answer::usage("port must be 0 to 65535"))
  }
  serve(db, warren_assets(), app => {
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
