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
  /// The wheel turned while an action ran, summed, scrolled once it ends:
  /// `{"kind": "scroll", …}`, or null.
  wheel : Json
  /// The target chosen for the next session, or the one this session is
  /// bound to: `ios/iphone`, or "" for none (ADR 0007).
  platform : String
  /// The runtime the provider renders the session on, `null` when unknown.
  runtime : Json
  /// The targets `/live/targets` offers, each available or with its remedy.
  targets : Array[Json]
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
  wheel: Json::null(),
  platform: "",
  runtime: Json::null(),
  targets: [],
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
  Wheel(Double, Double, Double, Double)
  Scene(String, Int32)
  Done(String, String)
  Type(String)
  Typed
  Project(String)
  Screen(String)
  Capture
  Export
  /// The targets and runtimes the providers have.
  Discovered(String)
  /// The target chosen for the next session.
  Platform(String)
  /// Ends this session, for another platform's.
  Leave
}

///|
/// This tab's live session, kept across a reload of the page, or "".
extern "js" fn kept_session() -> String =
  #| () => sessionStorage.getItem('moonlight-live') || ''

///|
/// Opens a live session as the signed-in owner, and keeps it for this tab.
/// Answers the session's JSON, or `{"error": …}`.
extern "js" fn open_session(body : String) -> @js.Promise[String] =
  #| async (body) => {
  #|   const opened = await fetch('/live', {method: 'POST', headers: {'X-Moonlight': 'live'}, body})
  #|   const text = await opened.text()
  #|   if (opened.ok) sessionStorage.setItem('moonlight-live', text)
  #|   else if (opened.status === 404) return JSON.stringify({error: '这个 Moonlight 没有接提供方：用 moonlight serve --provider 启动'})
  #|   return text || JSON.stringify({error: '无法连接提供方'})
  #| }

///|
/// Resumes this tab's session, or signs the owner in with the passkey and
/// opens one. Answers the session's JSON, or `{"error": …}`.
async fn live_open(body : String) -> String noraise {
  let kept = kept_session()
  if kept != "" {
    return kept
  }
  let why = ceremony("/owner/nonce", "/owner/session", "{}").wait() catch {
    _ => "通行密钥不可用"
  }
  guard why == "" else { return ({ "error": why } : Json).stringify() }
  open_session(body).wait() catch {
    _ => ({ "error": "无法连接提供方" } : Json).stringify()
  }
}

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
/// Where a wheel turned over the scene and by how much, each a fraction of
/// the scene's frame: x, y, and the deltas across and down, lines and pages
/// counted as the browser scrolls them.
extern "js" fn wheel_fractions(e : @dom.WheelEvent) -> FixedArray[Double] =
  #| (e) => {
  #|   const rect = e.currentTarget.getBoundingClientRect()
  #|   const unit = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? rect.height : 1
  #|   return [(e.clientX - rect.left) / rect.width, (e.clientY - rect.top) / rect.height,
  #|     e.deltaX * unit / rect.width, e.deltaY * unit / rect.height]
  #| }

///|
/// Whether a scroll container of the scene is under a point of it.
fn scrollable_at(controls : Array[Json], x : Double, y : Double) -> Bool {
  controls
  .iter()
  .any(c => {
    let r = field(c, "rect")
    let (rx, ry) = (number(field(r, "x")), number(field(r, "y")))
    let (w, h) = (number(field(r, "width")), number(field(r, "height")))
    array(field(c, "traits")).contains(Json::string("scrollable")) &&
    x >= rx.to_double() &&
    x < (rx + w).to_double() &&
    y >= ry.to_double() &&
    y < (ry + h).to_double()
  })
}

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
/// The targets and runtimes of `/live/targets`, or "".
extern "js" fn discover() -> @js.Promise[String] =
  #| () => fetch('/live/targets', {signal: AbortSignal.timeout(8000)}).then(r => r.ok ? r.text() : '').catch(() => '')

///|
/// Forgets this tab's session, as one ended.
extern "js" fn forget_session() -> Unit =
  #| () => sessionStorage.removeItem('moonlight-live')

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
  // Every input goes to the provider one at a time, as an action.
  let act = (next : Live, body : Json) => {
    guard !l.busy else { return (s, @cmd.none) }
    (
      with_live({ ..next, busy: true, }),
      call(l, "act", body.stringify(), t => Done("act", t), send),
    )
  }
  match m {
    Start => {
      let body : Json = if l.platform == "" {
        {}
      } else {
        { "target": @review.target_of_key(l.platform) }
      }
      (
        with_live({ ..l, busy: true, status: "", }),
        @cmd.perform(t => send(Lived(Opened(t))), () => {
          live_open(body.stringify())
        }),
      )
    }
    Discovered(body) => {
      let targets = array(field(parsed(body), "targets"))
      // The first available target is chosen until the owner chooses.
      let platform = if l.platform == "" &&
        targets.search_by(t => field(t, "available") is True) is Some(i) {
        words(field(targets[i], "key"))
      } else {
        l.platform
      }
      (with_live({ ..l, targets, platform, }), @cmd.none)
    }
    Platform(platform) => (with_live({ ..l, platform, status: "", }), @cmd.none)
    Leave => {
      forget_session()
      let next = { ..no_live, platform: l.platform, targets: l.targets, }
      (
        with_live(next),
        @cmd.batch([
          call(l, "close", "{}", _ => Platform(l.platform), send),
          @cmd.perform(t => send(Lived(Discovered(t))), () => {
            discover().wait() catch {
              _ => ""
            }
          }),
        ]),
      )
    }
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
      let l = {
        ..no_live,
        id,
        token,
        project,
        platform: @review.target_key(field(json, "target")),
        runtime: field(json, "runtime"),
        targets: l.targets,
      }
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
      if s.page != Live {
        (s, @cmd.none)
      } else if l.id == "" {
        (
          s,
          @cmd.perform(t => send(Lived(Discovered(t))), () => {
            discover().wait() catch {
              _ => ""
            }
          }),
        )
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
      let next = {
        ..l,
        state,
        status,
        platform: @review.target_key(field(json, "target")),
        runtime: field(json, "runtime"),
      }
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
      // A text field clicked becomes where typing goes.
      let typing = l.controls
        .iter()
        .any(c => {
          words(field(c, "semanticId")) == id &&
          array(field(c, "traits")).contains(Json::string("textField"))
        })
      act({ ..l, target: if typing { id } else { l.target }, }, {
        "kind": "click",
        "semanticId": id,
      })
    }
    Tap(x, y) => {
      let variant = field(l.state, "variant")
      act(l, {
        "kind": "click",
        "x": x * number(field(variant, "width")).to_double(),
        "y": y * number(field(variant, "height")).to_double(),
      })
    }
    // A scroll goes as whole scene points; what turns while an action runs
    // is summed and sent once it ends.
    Wheel(x, y, dx, dy) => {
      let queued = if l.busy { l.wheel } else { Json::null() }
      let dx = number(field(queued, "dx")) + dx.round().to_int()
      let dy = number(field(queued, "dy")) + dy.round().to_int()
      let body : Json = { "kind": "scroll", "x": x, "y": y, "dx": dx, "dy": dy }
      if l.busy {
        (with_live({ ..l, wheel: body, }), @cmd.none)
      } else if dx == 0 && dy == 0 {
        (s, @cmd.none)
      } else {
        act(l, body)
      }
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
        ("capture", _) if l.platform == "" =>
          "已截取为版本；会话没有绑定平台，这张图只作历史，不能认可"
        ("capture", _) => "已截取为版本，可在项目里认可"
        _ => ""
      }
      if verb == "act" && l.wheel is Object(_) {
        return (
          with_live({ ..l, status, wheel: Json::null(), }),
          @cmd.batch([
            refresh(l),
            call(l, "act", l.wheel.stringify(), t => Done("act", t), send),
          ]),
        )
      }
      (with_live({ ..l, busy: false, status, }), refresh(l))
    }
    Type(text) => (with_live({ ..l, text, }), @cmd.none)
    Typed =>
      if l.target == "" {
        (s, @cmd.none)
      } else {
        act({ ..l, text: "", }, {
          "kind": "type",
          "semanticId": l.target,
          "text": l.text,
        })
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
      @h.p(
        "选目标平台：会话开在真机运行该平台的提供方上，整个会话不变。没有这样的宿主就不开，模拟器、虚拟机和 Mac 上的兼容模式都不能代替。",
      ),
      platforms(l, send),
      say,
      @h.button(
        class="start",
        disabled=l.busy || chosen(l) is Some(false),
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
  // The wheel over a scroll container scrolls it in the app; elsewhere the
  // browser pans the frame.
  let (width, height) = (
    number(field(variant, "width")).to_double(),
    number(field(variant, "height")).to_double(),
  )
  attrs.on_wheel(e => {
    let f = wheel_fractions(e)
    let (x, y) = (f[0] * width, f[1] * height)
    guard scrollable_at(l.controls, x, y) else { return @cmd.none }
    e.prevent_default()
    send(Lived(Wheel(x, y, f[2] * width, f[3] * height)))
  })
  |> ignore
  @h.section(class="live", [
    @h.div(class="line", [
      @h.h2("现场"),
      @h.span(
        class="identity",
        "\{words(field(l.state, "scenario"))} · \{current} · 第 \{number(field(l.state, "frame"))} 帧",
      ),
    ]),
    @h.div(class="host line", [
      @h.small(
        "目标 \{@review.target_label(l.platform)}　实际宿主 " +
        (match @review.host_label(field(l.state, "observation")) {
          "" => {
            let runtime = @review.host_label({ "runtime": l.runtime })
            if runtime == "" {
              "未知"
            } else {
              runtime
            }
          }
          observed => observed
        }),
      ),
      if l.platform == "" {
        @h.small(
          class="ineligible",
          "未绑定平台：截取只作历史，不能认可",
        )
      } else {
        @h.fragment([])
      },
      @h.button(
        class="leave",
        disabled=l.busy,
        on_click=send(Lived(Leave)),
        "换平台",
      ),
    ]),
    say,
    @h.div(class="stage", [
      // The frame pans here, in the browser; a scroll container of the
      // scene scrolls in the app, by the wheel over it.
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

///|
/// Whether the target chosen is available: `None` for no target.
fn chosen(l : Live) -> Bool? {
  guard l.platform != "" else { return None }
  match l.targets.search_by(t => words(field(t, "key")) == l.platform) {
    Some(i) => Some(field(l.targets[i], "available") is True)
    None => Some(false)
  }
}

///|
/// The targets to open a session for, and, for one no runtime serves, why
/// and what to connect.
fn platforms(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  let options = [
    @h.option(
      value="",
      selected=l.platform == "",
      "不绑定平台（截取只作历史）",
    ),
    ..l.targets.map(t => {
      let key = words(field(t, "key"))
      @h.option(
        value=key,
        selected=key == l.platform,
        words(field(t, "label")) +
        (if field(t, "available") is True {
          "　" + @review.host_label({ "runtime": field(t, "runtime") })
        } else {
          "（没有宿主）"
        }),
      )
    }),
  ]
  let remedy = match
    l.targets.search_by(t => words(field(t, "key")) == l.platform) {
    Some(i) if !(field(l.targets[i], "available") is True) =>
      @h.p(class="remedy", words(field(l.targets[i], "remedy")))
    _ => @h.fragment([])
  }
  @h.div(class="platforms", [
    @h.select(
      class="platform",
      disabled=l.busy,
      on_change=send.map(key => Lived(Platform(key))),
      options,
    ),
    remedy,
  ])
}
