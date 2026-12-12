///|
async fn serve(db : String, number : String) -> Unit {
  let port : Int32 = @json.from_json(@json.parse(number)) catch { _ => -1 }
  guard port >= 0 && port <= 65535 else {
    return finish(@core.Answer::usage("port must be 0 to 65535"))
  }
  let assets = warren_assets()
  guard !assets.is_empty() else {
    return finish(
      @core.Answer::usage(
        "run the bundled executable from packaging/release.sh dry",
      ),
    )
  }
  try {
    let app = @moonback.App(ctx => {
      ctx.add_middleware(
        @static.from_assets(assets, rewrite_trailing_slash_index=true),
      )
      ctx.get("/library", (_, res) => {
        res.send_json(@service.library(db), headers={
          "Cache-Control": "no-store",
        })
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
    let listener = @moonback.listen(host="127.0.0.1", port=port.to_uint16())
    @output.answer({ "url": "http://\{listener.local_addr()}" })
    app.serve(listener)
  } catch {
    error => finish(@core.Answer::usage("cannot serve: \{error}"))
  }
}
