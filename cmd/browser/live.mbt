///|
/// The owner's live session as this tab shows it. Its frame lives in the
/// tab only: a capture is the one way it becomes a version (ADR 0003).
#derive(Eq)
priv struct Live {
  id : String
  token : String
  /// The SceneState last read: scenario, variant, generation and frame.
  state : @wire.State
  /// The frame shown, an object URL of this tab, and the number it is.
  frame : String
  shown : Int32
  controls : Array[@wire.Control]
  variants : Array[@wire.Variant]
  /// The variant the list highlights and the steps count from: the last
  /// one chosen, or the scene's own.
  at : Int32
  /// A switch to `at` waits for the action running: clicks while busy
  /// switch once, to the last one.
  queued : Bool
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
  targets : Array[@wire.Target]
}

///|
let no_live : Live = {
  id: "",
  token: "",
  state: @wire.no_state,
  frame: "",
  shown: 0,
  controls: [],
  variants: [],
  at: 0,
  queued: false,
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
  /// Reload or reset the scene.
  Scene(String)
  /// Switch to this variant, at once or once the session is free.
  Pick(Int32)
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
/// What a new state says changed in the scene since the one shown: a new
/// generation from elsewhere is a reload by the provider, which makes the
/// shown controls stale.
fn transition(before : @wire.State, after : @wire.State) -> String {
  if before.generation == 0 || before.generation == after.generation {
    return ""
  }
  "场景已重载（第 \{after.generation} 代），控件已刷新"
}

///|
/// The targets and runtimes of `/live/targets`, or "": a target an iOS app
/// on a Mac serves in compatibility mode among them, as the owner opted in
/// (ADR 0008).
extern "js" fn discover() -> @js.Promise[String] =
  #| () => fetch('/live/targets?accept=compatibility', {signal: AbortSignal.timeout(8000)}).then(r => r.ok ? r.text() : '').catch(() => '')

///|
/// Reads the targets and runtimes into the page.
fn discovery(send : @cmd.Emit[Msg]) -> @cmd.Cmd {
  @cmd.perform(t => send(Lived(Discovered(t))), () => {
    discover().wait() catch {
      _ => ""
    }
  })
}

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
      let body = start_body(l)
      (
        with_live({ ..l, busy: true, status: "", }),
        @cmd.perform(t => send(Lived(Opened(t))), () => {
          live_open(body.stringify())
        }),
      )
    }
    Discovered(body) => {
      let targets = @wire.targets_of(@wire.parsed(body))
      // The first available target is chosen until the owner chooses.
      let platform = if l.platform == "" &&
        targets.iter().find_first(t => t.available) is Some(t) {
        t.key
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
          discovery(send),
        ]),
      )
    }
    Opened(body) => {
      let opened = @wire.answer_of(body)
      guard opened.id != "" && opened.token != "" else {
        return (
          with_live({ ..l, busy: false, status: opened.error, }),
          @cmd.none,
        )
      }
      let project = match s.origin {
        Wall(name) => name
        _ => l.project
      }
      let l = {
        ..no_live,
        id: opened.id,
        token: opened.token,
        project,
        platform: @review.target_key(opened.target),
        runtime: opened.runtime,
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
        (s, discovery(send))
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
      let stated = @wire.answer_of(body)
      if stated.ended {
        return (with_live({ ..no_live, status: stated.error, }), @cmd.none)
      }
      guard stated.state is Some(state) else {
        return (with_live({ ..l, status: stated.error, }), @cmd.none)
      }
      let lost = stated.lost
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
        // Only a scene that changed moves the list: a poll answered before
        // a switch ended is stale.
        at: if state.scenario == l.state.scenario &&
          state.variant == l.state.variant {
          l.at
        } else {
          scene_at(l, state)
        },
        platform: @review.target_key(stated.target),
        runtime: stated.runtime,
      }
      let fetches = []
      if state.frame != l.shown {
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
      (with_live({ ..next, shown: state.frame, }), @cmd.batch(fetches))
    }
    Framed(url) => (with_live({ ..l, frame: url, }), @cmd.none)
    Inspected(body) =>
      (
        with_live({ ..l, controls: @wire.controls_of(@wire.parsed(body)), }),
        @cmd.none,
      )
    Listed(body) => {
      let listed = { ..l, variants: @wire.variants_of(@wire.parsed(body)), }
      (with_live({ ..listed, at: scene_at(listed, l.state), }), @cmd.none)
    }
    Act(id) => {
      // A text field clicked becomes where typing goes.
      let typing = l.controls
        .iter()
        .any(c => c.semantic == id && c.has("textField"))
      act({ ..l, target: if typing { id } else { l.target }, }, {
        "kind": "click",
        "semanticId": id,
      })
    }
    Tap(x, y) =>
      act(l, {
        "kind": "click",
        "x": x * l.state.width,
        "y": y * l.state.height,
      })
    // A scroll goes as whole scene points; what turns while an action runs
    // is summed and sent once it ends.
    Wheel(x, y, dx, dy) => {
      let (qx, qy) = match l.wheel {
        Object({ "dx": Number(qx, ..), "dy": Number(qy, ..), .. }) if l.busy =>
          (qx.to_int(), qy.to_int())
        _ => (0, 0)
      }
      let dx = qx + dx.round().to_int()
      let dy = qy + dy.round().to_int()
      let body : Json = { "kind": "scroll", "x": x, "y": y, "dx": dx, "dy": dy }
      if l.busy {
        (with_live({ ..l, wheel: body, }), @cmd.none)
      } else if dx == 0 && dy == 0 {
        (s, @cmd.none)
      } else {
        act(l, body)
      }
    }
    Scene(verb) =>
      (
        with_live({ ..l, busy: true, target: "", }),
        call(l, verb, "{}", t => Done(verb, t), send),
      )
    // The highlight and the count follow the click at once; the session
    // switches now, or once the action running ends.
    Pick(at) =>
      if l.busy {
        (with_live({ ..l, at, queued: true, }), @cmd.none)
      } else {
        let next = { ..l, at, busy: true, target: "", }
        (with_live(next), switch_to(next, send))
      }
    Done(verb, body) => {
      let status = match (verb, @wire.answer_of(body).error) {
        (_, why) if why != "" => "未执行：" + why
        ("reload", _) => "已按新代码重载，保留了输入"
        ("reset", _) => "已重置，场景回到起点"
        ("select", _) => "已切换，场景从头开始"
        ("capture", _) if l.platform == "" =>
          "已截取为版本；会话没有绑定平台，这张图只作历史，不能认可"
        ("capture", _) => "已截取为版本，可在项目里认可"
        _ => ""
      }
      // A switch chosen meanwhile starts the scene again: what turned
      // before it is dropped.
      if l.queued {
        let next = {
          ..l,
          status,
          queued: false,
          wheel: Json::null(),
          target: "",
        }
        return (
          with_live(next),
          @cmd.batch([refresh(l), switch_to(next, send)]),
        )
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
      let idle = { ..l, busy: false, status, }
      // A switch refused leaves the scene where it was: so does the list.
      let at = if verb == "select" && status.has_prefix("未执行") {
        scene_at(idle, l.state)
      } else {
        l.at
      }
      (with_live({ ..idle, at, }), refresh(l))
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
        disabled=l.busy ||
          (l.platform != "" && !(chosen(l) is Some({ available: true, .. }))),
        on_click=send(Lived(Start)),
        "用通行密钥开始",
      ),
    ])
  }
  let current = @review.variant_label(l.state.variant)
  let attrs = @h.Attrs::build()
  attrs.on_click(e => send(Lived(Tap(fraction(e, true), fraction(e, false)))))
  |> ignore
  // The wheel over a scroll container scrolls it in the app; elsewhere the
  // browser pans the frame.
  let (width, height) = (l.state.width, l.state.height)
  attrs.on_wheel(e => {
    let f = wheel_fractions(e)
    let (x, y) = (f[0] * width, f[1] * height)
    guard @wire.scroll_container(l.controls, x, y) is Some(_) else {
      return @cmd.none
    }
    e.prevent_default()
    send(Lived(Wheel(x, y, f[2] * width, f[3] * height)))
  })
  |> ignore
  @h.section(class="live", [
    @h.div(class="line", [
      @h.h2("现场"),
      @h.span(
        class="identity",
        "\{l.state.scenario} · \{current} · 第 \{l.state.frame} 帧",
      ),
    ]),
    @h.div(class="host line", [
      @h.small(
        "目标 \{@review.target_label(l.platform)}　实际宿主 " +
        (match @review.host_label(l.state.observation) {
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
      scenes(l, send),
      // The frame pans here, in the browser; a scroll container of the
      // scene scrolls in the app, by the wheel over it.
      @h.div(class="scene", [
        @h.div(class="screen", attrs~, [
          if l.frame == "" {
            @h.div(class="empty", "载入画面…")
          } else {
            @h.img(src=l.frame, alt="现场画面", width=width.to_int())
          },
        ]),
      ]),
      @h.aside(class="console", [
        steps(l.at, l.variants.length(), at => send(Lived(Pick(at)))),
        @h.div(class="line", [
          @h.button(
            class="reload",
            disabled=l.busy,
            on_click=send(Lived(Scene("reload"))),
            "重载",
          ),
          @h.button(
            class="reset",
            disabled=l.busy,
            on_click=send(Lived(Scene("reset"))),
            "重置",
          ),
        ]),
        @h.ul(
          class="controls",
          l.controls.map(c => {
            let id = c.semantic
            @h.li([
              @h.button(
                class="control" + active(id == l.target),
                disabled=l.busy || c.has("disabled"),
                on_click=send(Lived(Act(id))),
                [@h.span(c.label), @h.small(id)],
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
/// The body of the request that opens a session: the chosen row's target,
/// which carries the opt-in where it needs it (ADR 0008); the chosen key's
/// target for a row no provider listed; none for none chosen.
fn start_body(l : Live) -> Json {
  match chosen(l) {
    _ if l.platform == "" => {}
    Some({ target, .. }) if target is Object(_) => { "target": target }
    _ => { "target": @review.target_of_key(l.platform) }
  }
}

///|
/// The chosen target's row of `/live/targets`, none for none chosen or one
/// no provider listed.
fn chosen(l : Live) -> @wire.Target? {
  guard l.platform != "" else { return None }
  l.targets.iter().find_first(t => t.key == l.platform)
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
      @h.option(
        value=t.key,
        selected=t.key == l.platform,
        t.label +
        (if t.available {
          "　" + @review.host_label({ "runtime": t.runtime })
        } else {
          "（没有宿主）"
        }),
      )
    }),
  ]
  let remedy = match chosen(l) {
    Some({ remedy: why, .. }) if why != "" => @h.p(class="remedy", why)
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

///|
/// Where the scene `state` names is in the list, while no switch is under
/// way; the one chosen otherwise.
fn scene_at(l : Live, state : @wire.State) -> Int32 {
  guard !l.busy && !l.queued else { return l.at }
  l.variants
  .search_by(v => v.scenario == state.scenario && v.variant == state.variant)
  .unwrap_or(l.at)
}

///|
/// Switches the session to the variant `l.at` names.
fn switch_to(l : Live, send : @cmd.Emit[Msg]) -> @cmd.Cmd {
  guard l.variants.get(l.at) is Some(v) else {
    return send(Lived(Done("select", "{}")))
  }
  let body : Json = { "scenario": v.scenario, "variant": v.variant }
  call(l, "select", body.stringify(), t => Done("select", t), send)
}

///|
/// Every variant, scene by scene: the scene's title once, then a row for
/// each of its variants, the one at `l.at` highlighted.
fn scenes(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  let groups : Array[@h.Html] = []
  let rows : Array[@h.Html] = []
  for i, v in l.variants {
    if i == 0 || l.variants[i - 1].scenario != v.scenario {
      if rows.length() > 0 {
        groups.push(@h.div(class="scenario", rows.copy()))
        rows.clear()
      }
      rows.push(@h.small(v.title))
    }
    rows.push(
      @h.button(
        class="pick" + active(i == l.at),
        on_click=send(Lived(Pick(i))),
        @review.variant_label(v.variant),
      ),
    )
  }
  if rows.length() > 0 {
    groups.push(@h.div(class="scenario", rows))
  }
  @h.aside(class="rail", groups)
}
