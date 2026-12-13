///|
/// The owner's live session as this tab shows it. Its frame lives in the
/// tab only: a capture is the one way it becomes a version (ADR 0003).
#derive(Eq)
priv struct Live {
  id : String
  token : String
  /// The SceneState last read: provider, session, scenario, variant,
  /// generation, revision and frame.
  state : Json
  /// The frame shown, an object URL of this tab, and the number it is.
  frame : String
  shown : Int32
  controls : Array[Json]
  variants : Array[Json]
  /// What changed the scene, said until the next change: a reload, a
  /// reset, a lost scene, a refusal.
  status : String
  target : String
  text : String
  project : String
  screen : String
  busy : Bool
}

///|
let no_live : Live = {
  id: "",
  token: "",
  state: Json::null(),
  frame: "",
  shown: 0,
  controls: [],
  variants: [],
  status: "",
  target: "",
  text: "",
  project: "",
  screen: "",
  busy: false,
}

///|
priv enum LiveMsg {
  Start
  Opened(String)
  Poll
  Stated(String)
  Framed(String)
  Inspected(String)
  Listed(String)
  Act(String)
  Tap(Double, Double)
  Scene(String, Int32)
  Done(String, String)
  Type(String)
  Typed
  Project(String)
  Screen(String)
  Capture
  Export
}

///|
/// Signs the owner in for live control with their passkey on localhost,
/// then opens a session, or resumes this tab's. Answers the session's JSON,
/// or `{"error": …}`.
extern "js" fn live_open() -> @js.Promise[String] =
  #| async () => {
  #|   const kept = sessionStorage.getItem('moonlight-live')
  #|   if (kept) return kept
  #|   if (location.hostname !== 'localhost') {
  #|     location.replace(location.href.replace(location.hostname, 'localhost'))
  #|     return JSON.stringify({error: '正在切换到 localhost'})
  #|   }
  #|   const b64 = buf => btoa(String.fromCharCode(...new Uint8Array(buf)))
  #|   const bytes = s => Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/').padEnd(Math.ceil(s.length/4)*4,'=')), c => c.charCodeAt(0))
  #|   try {
  #|     const {owner} = await fetch('/owner').then(r => r.json())
  #|     if (!owner) return JSON.stringify({error: '还没有主人：先在一张截图上点 ✓ 登记通行密钥'})
  #|     const asked = await fetch('/owner/nonce').then(r => r.json())
  #|     const got = await navigator.credentials.get({publicKey: {challenge: bytes(asked.challenge),
  #|       rpId: 'localhost', userVerification: 'required',
  #|       allowCredentials: [{type: 'public-key', id: bytes(owner.credential)}]}})
  #|     const signed = await fetch('/owner/session', {method: 'POST',
  #|       headers: {'Content-Type': 'application/json', 'X-Moonlight': 'owner'},
  #|       body: JSON.stringify({nonce: JSON.parse(asked.statement).nonce, credential: owner.credential,
  #|         authenticator: b64(got.response.authenticatorData), client: b64(got.response.clientDataJSON),
  #|         signature: b64(got.response.signature)})})
  #|     if (!signed.ok) return JSON.stringify({error: '不是主人的通行密钥'})
  #|     const opened = await fetch('/live', {method: 'POST', headers: {'X-Moonlight': 'live'}, body: '{}'})
  #|     const text = await opened.text()
  #|     if (opened.ok) sessionStorage.setItem('moonlight-live', text)
  #|     else if (opened.status === 404) return JSON.stringify({error: '这个 Moonlight 没有接提供方：用 moonlight serve --provider 启动'})
  #|     return text || JSON.stringify({error: '无法连接提供方'})
  #|   } catch (e) {
  #|     return JSON.stringify({error: e && e.name === 'NotAllowedError' ? '已取消' : '通行密钥不可用'})
  #|   }
  #| }

///|
/// One call of the session's routes with its token: the answer's JSON, or
/// `{"error": …}`. A session the server no longer has is forgotten.
extern "js" fn live_call(
  id : String,
  token : String,
  path : String,
  body : String,
) -> @js.Promise[String] =
  #| (id, token, path, body) => fetch('/live/' + id + '/' + path, body
  #|     ? {method: 'POST', body, headers: {'Content-Type': 'application/json', 'X-Moonlight': 'live', 'X-Moonlight-Live': token}}
  #|     : {headers: {'X-Moonlight-Live': token}, signal: AbortSignal.timeout(8000)})
  #|   .then(async r => {
  #|     if (r.status === 404) { sessionStorage.removeItem('moonlight-live'); return JSON.stringify({error: '会话已结束，场景状态已丢失', ended: true}) }
  #|     return (await r.text()) || JSON.stringify({error: '请求被拒绝'})
  #|   })
  #|   .catch(() => JSON.stringify({error: '连接中断，正在重连…'}))

///|
/// The session's frame as an object URL of this tab, the previous one
/// released; the previous one again when none came.
extern "js" fn live_frame(
  id : String,
  token : String,
  previous : String,
) -> @js.Promise[String] =
  #| (id, token, previous) => fetch('/live/' + id + '/frame', {headers: {'X-Moonlight-Live': token}})
  #|   .then(r => r.ok ? r.blob() : null)
  #|   .then(b => { if (!b) return previous; if (previous) URL.revokeObjectURL(previous); return URL.createObjectURL(b) })
  #|   .catch(() => previous)

///|
/// Hands the recording to the owner as a file, for trot-cli.
extern "js" fn save_recording(
  id : String,
  token : String,
) -> @js.Promise[String] =
  #| (id, token) => fetch('/live/' + id + '/recording', {headers: {'X-Moonlight-Live': token}})
  #|   .then(r => r.text()).then(json => {
  #|     const a = document.createElement('a')
  #|     a.href = URL.createObjectURL(new Blob([json], {type: 'application/json'}))
  #|     a.download = 'moonlight-recording.json'
  #|     a.click()
  #|     return ''
  #|   })

///|
fn field(json : Json, key : String) -> Json {
  match json {
    Object(o) => o.get(key).unwrap_or(Json::null())
    _ => Json::null()
  }
}

///|
fn number(json : Json) -> Int32 {
  match json {
    Number(n, ..) => n.to_int()
    _ => 0
  }
}

///|
fn words(json : Json) -> String {
  match json {
    String(s) => s
    _ => ""
  }
}

///|
fn array(json : Json) -> Array[Json] {
  match json {
    Array(a) => a
    _ => []
  }
}

///|
fn parsed(body : String) -> Json {
  @json.parse(body) catch {
    _ => Json::null()
  }
}

///|
/// What a new state says changed in the scene since the one shown: a new
/// generation from elsewhere is a reload by the provider, which makes the
/// shown controls stale.
fn transition(before : Json, after : Json) -> String {
  let was = number(field(before, "generation"))
  if was == 0 || was == number(field(after, "generation")) {
    return ""
  }
  "场景已重载（第 \{number(field(after, "generation"))} 代），控件已刷新"
}

///|
fn call(
  l : Live,
  path : String,
  body : String,
  answer : (String) -> LiveMsg,
  send : @cmd.Emit[Msg],
) -> @cmd.Cmd {
  @cmd.perform(t => send(Lived(answer(t))), () => {
    live_call(l.id, l.token, path, body).wait() catch {
      _ => ""
    }
  })
}

///|
fn live_update(
  s : Model,
  m : LiveMsg,
  send : @cmd.Emit[Msg],
) -> (Model, @cmd.Cmd) {
  let l = s.live
  let with_live = (live : Live) => { ..s, live, }
  let refresh = (l : Live) => {
    @cmd.batch([
      call(l, "state", "", t => Stated(t), send),
      call(l, "inspect", "", t => Inspected(t), send),
    ])
  }
  match m {
    Start =>
      (
        with_live({ ..l, busy: true, status: "", }),
        @cmd.perform(t => send(Lived(Opened(t))), () => {
          live_open().wait() catch {
            _ => ""
          }
        }),
      )
    Opened(body) => {
      let json = parsed(body)
      guard field(json, "id") is String(id) &&
        field(json, "token") is String(token) else {
        return (
          with_live({ ..l, busy: false, status: words(field(json, "error")), }),
          @cmd.none,
        )
      }
      let project = match s.origin {
        Wall(name) => name
        _ => l.project
      }
      let l = { ..no_live, id, token, project, }
      (
        with_live(l),
        @cmd.batch([
          call(l, "scenarios", "", t => Listed(t), send),
          refresh(l),
          send(Lived(Poll)),
        ]),
      )
    }
    // While the page shows, the state is read twice a second; a new frame
    // is fetched only when the state names one.
    Poll =>
      if s.page != Live || l.id == "" {
        (s, @cmd.none)
      } else {
        (
          s,
          @cmd.batch([
            call(l, "state", "", t => Stated(t), send),
            @cmd.delay(send(Lived(Poll)), 500),
          ]),
        )
      }
    Stated(body) => {
      let json = parsed(body)
      if field(json, "ended") is True {
        return (
          with_live({ ..no_live, status: words(field(json, "error")), }),
          @cmd.none,
        )
      }
      let state = field(json, "state")
      guard state is Object(_) else {
        return (
          with_live({ ..l, status: words(field(json, "error")), }),
          @cmd.none,
        )
      }
      let lost = words(field(json, "lost"))
      let changed = transition(l.state, state)
      let status = if lost != "" {
        lost
      } else if changed != "" {
        changed
      } else {
        l.status
      }
      let next = { ..l, state, status, }
      let fetches = []
      if number(field(state, "frame")) != l.shown {
        fetches.push(
          @cmd.perform(url => send(Lived(Framed(url))), () => {
            live_frame(l.id, l.token, l.frame).wait() catch {
              _ => l.frame
            }
          }),
        )
      }
      if lost != "" || changed != "" {
        fetches.push(call(l, "inspect", "", t => Inspected(t), send))
      }
      (
        with_live({ ..next, shown: number(field(state, "frame")), }),
        @cmd.batch(fetches),
      )
    }
    Framed(url) => (with_live({ ..l, frame: url, }), @cmd.none)
    Inspected(body) =>
      (
        with_live({ ..l, controls: array(field(parsed(body), "controls")), }),
        @cmd.none,
      )
    Listed(body) => {
      let variants : Array[Json] = []
      for scenario in array(field(parsed(body), "scenarios")) {
        for variant in array(field(scenario, "variants")) {
          variants.push({
            "scenario": field(scenario, "id"),
            "title": field(scenario, "title"),
            "variant": variant,
          })
        }
      }
      (with_live({ ..l, variants, }), @cmd.none)
    }
    Act(id) => {
      let control = l.controls.search_by(c => {
        words(field(c, "semanticId")) == id
      })
      let typing = control
        .map(i => {
          array(field(l.controls[i], "traits")).contains(
            Json::string("textField"),
          )
        })
        .unwrap_or(false)
      let body : Json = { "kind": "click", "semanticId": id }
      (
        with_live({
          ..l,
          busy: true,
          target: if typing {
            id
          } else {
            l.target
          },
        }),
        call(l, "act", body.stringify(), t => Done("act", t), send),
      )
    }
    Tap(x, y) => {
      let variant = field(l.state, "variant")
      let body : Json = {
        "kind": "click",
        "x": x * number(field(variant, "width")).to_double(),
        "y": y * number(field(variant, "height")).to_double(),
      }
      (
        with_live({ ..l, busy: true, }),
        call(l, "act", body.stringify(), t => Done("act", t), send),
      )
    }
    Scene(verb, index) => {
      let body : Json = if verb == "select" && l.variants.get(index) is Some(v) {
        { "scenario": field(v, "scenario"), "variant": field(v, "variant") }
      } else {
        {}
      }
      (
        with_live({ ..l, busy: true, target: "", }),
        call(l, verb, body.stringify(), t => Done(verb, t), send),
      )
    }
    Done(verb, body) => {
      let json = parsed(body)
      let status = match (verb, field(json, "error")) {
        (_, String(why)) => "未执行：" + why
        ("reload", _) => "已按新代码重载，保留了输入"
        ("reset", _) => "已重置，场景回到起点"
        ("select", _) => "已切换，场景从头开始"
        ("capture", _) => "已截取为版本，可在项目里认可"
        _ => ""
      }
      (with_live({ ..l, busy: false, status, }), refresh(l))
    }
    Type(text) => (with_live({ ..l, text, }), @cmd.none)
    Typed => {
      guard l.target != "" && !l.busy else { return (s, @cmd.none) }
      let body : Json = {
        "kind": "type",
        "semanticId": l.target,
        "text": l.text,
      }
      (
        with_live({ ..l, busy: true, text: "", }),
        call(l, "act", body.stringify(), t => Done("type", t), send),
      )
    }
    Project(project) => (with_live({ ..l, project, }), @cmd.none)
    Screen(screen) => (with_live({ ..l, screen, }), @cmd.none)
    Capture => {
      guard l.project.trim() != "" && l.screen.trim() != "" && !l.busy else {
        return (s, @cmd.none)
      }
      let body : Json = {
        "project": l.project.trim().to_owned(),
        "screen": l.screen.trim().to_owned(),
      }
      (
        with_live({ ..l, busy: true, }),
        @cmd.batch([
          call(l, "capture", body.stringify(), t => Done("capture", t), send),
          fetch_library(send),
        ]),
      )
    }
    Export =>
      (
        s,
        @cmd.perform(_ => send(Lived(Done("export", ""))), () => {
          save_recording(l.id, l.token).wait() catch {
            _ => ""
          }
        }),
      )
  }
}

///|
fn live_page(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  let l = s.live
  let say = if l.status == "" {
    @h.fragment([])
  } else {
    @h.p(class="status", l.status)
  }
  if l.id == "" {
    return @h.section(class="live", [
      @h.h2("现场"),
      @h.p(
        "在本机的场景提供方上操作 App：切换场景和外观，点按、输入、重载。只有你用通行密钥打开的会话听你的；代理各自开自己的会话。",
      ),
      say,
      @h.button(
        class="start",
        disabled=l.busy,
        on_click=send(Lived(Start)),
        "用通行密钥开始",
      ),
    ])
  }
  let variant = field(l.state, "variant")
  let current = @review.variant_label(variant)
  let attrs = @h.Attrs::build()
  attrs.on_click(e => send(Lived(Tap(fraction(e, true), fraction(e, false)))))
  |> ignore
  @h.section(class="live", [
    @h.div(class="line", [
      @h.h2("现场"),
      @h.span(
        class="identity",
        "\{words(field(l.state, "scenario"))} · \{current} · 第 \{number(field(l.state, "frame"))} 帧",
      ),
    ]),
    say,
    @h.div(class="stage", [
      // The scene scrolls and pans here, in the browser: the profile has
      // no scroll command, so nothing of it reaches the provider.
      @h.div(class="scene", [
        @h.div(class="screen", attrs~, [
          if l.frame == "" {
            @h.div(class="empty", "载入画面…")
          } else {
            @h.img(
              src=l.frame,
              alt="现场画面",
              width=number(field(variant, "width")),
            )
          },
        ]),
      ]),
      @h.aside(class="console", [
        @h.div(class="line", [
          @h.select(
            class="variants",
            disabled=l.busy,
            on_change=send.map(i => Lived(Scene("select", number(parsed(i))))),
            l.variants.mapi((i, v) => {
              let label = "\{words(field(v, "title"))} · \{@review.variant_label(field(v, "variant"))}"
              @h.option(
                value=i.to_string(),
                selected=field(v, "variant") == variant,
                label,
              )
            }),
          ),
          @h.button(
            class="reload",
            disabled=l.busy,
            on_click=send(Lived(Scene("reload", 0))),
            "重载",
          ),
          @h.button(
            class="reset",
            disabled=l.busy,
            on_click=send(Lived(Scene("reset", 0))),
            "重置",
          ),
        ]),
        @h.ul(
          class="controls",
          l.controls.map(c => {
            let id = words(field(c, "semanticId"))
            let traits = array(field(c, "traits"))
            @h.li([
              @h.button(
                class="control" + active(id == l.target),
                disabled=l.busy || traits.contains(Json::string("disabled")),
                on_click=send(Lived(Act(id))),
                [@h.span(words(field(c, "label"))), @h.small(id)],
              ),
            ])
          }),
        ),
        @h.form(class="type", on_submit=send(Lived(Typed)), [
          @h.input(
            value=l.text,
            placeholder=if l.target == "" {
              "先点一个输入框"
            } else {
              "输入到 " + l.target
            },
            on_input=send.map(t => Lived(Type(t))),
          ),
          @h.button(type_="submit", disabled=l.target == "" || l.busy, "输入"),
        ]),
        @h.form(class="capture", on_submit=send(Lived(Capture)), [
          @h.input(
            value=l.project,
            placeholder="项目",
            on_input=send.map(t => Lived(Project(t))),
          ),
          @h.input(
            value=l.screen,
            placeholder="画面名，例如 Sign in",
            on_input=send.map(t => Lived(Screen(t))),
          ),
          @h.button(
            type_="submit",
            disabled=l.project.trim() == "" || l.screen.trim() == "" || l.busy,
            "截取为版本",
          ),
        ]),
        @h.button(
          class="export",
          on_click=send(Lived(Export)),
          "导出录制给 trot-cli",
        ),
      ]),
    ]),
  ])
}
