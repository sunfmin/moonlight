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
  busy : Bool
  /// The notes made on the frozen frame, in the order made: the frame
  /// stays as it was while there are any, and «发送» files them together
  /// (ADR 0009).
  notes : Array[LiveNote]
  /// The note the pointer is drawing now: where it went down, and how far
  /// it has moved since, as fractions of the frame.
  drawing : LiveNote?
  /// Why this session cannot be annotated, "" when it can: the provider
  /// serves a profile older than 1.4.
  annotation : String
  /// The notes the last «发送» filed, for the link to them in 反馈, and
  /// where they go.
  sent : Array[Int32]
  destination : String
  /// The live capture made of the frozen frame, 0 before one: «复制上下文»
  /// and «发反馈» share it (ADR 0010).
  captured : Int32
  /// The context «复制上下文» copied for the frozen frame, its discussion,
  /// and whether the clipboard took it; "" before one.
  context : String
  discussion : Int32
  copied : Bool
  /// The notes outlived the session they were made in (ADR 0017): they lie on
  /// whatever frame the new one shows, until another note freezes it or they
  /// are captured.
  adrift : Bool
  /// The id of the app chosen last, here or before, which the next session
  /// opens on while it runs; and the name of the app this session shows.
  app : String
  app_name : String
  /// The target chosen for the next session, or the one this session is
  /// bound to: `ios/iphone`, or "" for none (ADR 0007).
  platform : String
  /// The runtime the provider renders the session on, `null` when unknown.
  runtime : Json
  /// The apps `/live/targets` offers, each with its targets.
  apps : Array[@wire.App]
  /// Whether the owner chose `platform`, else it follows what is available.
  chose : Bool
  /// Whether this serve has a provider to open a session on: none until
  /// `/live/targets` answers.
  connected : Bool?
  /// The round of polls that goes on: a newer one ends the older.
  beat : Int32
}

///|
/// One note on the frozen frame: a point, or a box from it when `width` and
/// `height` are not 0, in fractions of the frame from its top left.
#derive(Eq)
priv struct LiveNote {
  x : Double
  y : Double
  width : Double
  height : Double
  text : String
  token : String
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
  busy: false,
  notes: [],
  drawing: None,
  annotation: "",
  sent: [],
  destination: "",
  captured: 0,
  context: "",
  discussion: 0,
  copied: false,
  adrift: false,
  app: "",
  app_name: "",
  platform: "",
  runtime: Json::null(),
  apps: [],
  chose: false,
  connected: None,
  beat: 0,
}

///|
priv enum LiveMsg {
  Start
  Opened(String)
  /// Starts polling, in a new round; the next poll of a round.
  Poll
  Beat(Int32)
  Stated(String)
  Framed(String)
  Inspected(String)
  Listed(String)
  Act(String)
  /// Scrolls the scroll container named, up (-1) or down (1).
  Scroll(String, Int32)
  /// Reload or reset the scene.
  Scene(String)
  /// Switch to this variant, at once or once the session is free.
  Pick(Int32)
  Done(String, String)
  Type(String)
  Typed
  /// The pointer went down on the frame, moved, and came up there, at
  /// these fractions of it: a point where it did not move, else a box.
  Press(Double, Double)
  Drag(Double, Double)
  Release(Double, Double)
  /// The text of the note at this index.
  Write(Int32, String)
  /// Drops the note at this index; the frame goes live with the last.
  Drop(Int32)
  Discard
  /// Files the notes; the answer of the filing.
  Deliver
  Delivered(String)
  /// Copies the selection's context for the owner's own agent; the answer,
  /// and whether the clipboard took it.
  Hand
  Handed(String)
  Pasted(Bool)
  Export
  /// The apps the providers show, each with its targets.
  Discovered(String)
  /// The app chosen for the next session.
  App(String)
  /// The target chosen for the next session.
  Platform(String)
  /// Ends this session, for another app's or platform's.
  Leave
  /// What the session of this id answered, dropped once another is open.
  Of(String, LiveMsg)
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
  #|   return text || JSON.stringify({error: '无法连接提供方'})
  #| }

///|
/// Whether this browser holds the owner's sign-in: only then are the
/// sessions listed.
extern "js" fn signed_in() -> @js.Promise[Bool] =
  #| () => fetch('/live').then(r => r.ok).catch(() => false)

///|
/// The id of the app chosen last in this browser, or "".
extern "js" fn last_app() -> String =
  #| () => { try { return localStorage.getItem('moonlight-live-app') || '' } catch { return '' } }

///|
/// Keeps the app chosen last, for when the page is opened again.
extern "js" fn keep_app(id : String) -> Unit =
  #| id => { try { localStorage.setItem('moonlight-live-app', id) } catch {} }

///|
/// Resumes this tab's session, or opens one, the owner signed in with the
/// passkey first unless this browser still is. Answers the session's JSON, or `{"error": …}`.
async fn live_open(body : String) -> String noraise {
  let kept = kept_session()
  if kept != "" {
    return kept
  }
  let owner = signed_in().wait() catch { _ => false }
  if !owner {
    let why = ceremony("/owner/nonce", "/owner/session", "{}").wait() catch {
      _ => "通行密钥不可用"
    }
    guard why == "" else { return ({ "error": why } : Json).stringify() }
  }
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
  #|     if (r.status === 404) { if (JSON.parse(sessionStorage.getItem('moonlight-live') || '{}').id === id) sessionStorage.removeItem('moonlight-live'); return JSON.stringify({error: '会话已结束，场景状态已丢失', ended: true}) }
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
/// The apps of `/live/targets`, or "": a target an iOS app
/// on a Mac serves in compatibility mode among them, as the owner opted in
/// (ADR 0008).
extern "js" fn discover() -> @js.Promise[String] =
  #| () => fetch('/live/targets?accept=compatibility', {signal: AbortSignal.timeout(8000)}).then(r => r.ok ? r.text() : '').catch(() => '')

///|
/// Reads the apps and their targets into the page.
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
/// Runs what asks the session `l` something, its answer tagged with the
/// session: one that arrives once another is open would show that other
/// app's frame or state under this one's name.
fn call(
  l : Live,
  path : String,
  body : String,
  answer : (String) -> LiveMsg,
  send : @cmd.Emit[Msg],
) -> @cmd.Cmd {
  @cmd.perform(t => send(Lived(Of(l.id, answer(t)))), () => {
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
  // Every input goes to the provider one at a time, as an action, and
  // none while the frame is frozen for notes: they would mark pixels the
  // app has left.
  let act = (next : Live, body : Json) => {
    guard idle(l) && !frozen(l) else { return (s, @cmd.none) }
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
      let answer = @wire.parsed(body)
      // Only a serve that says so has no provider: an answer lost on the way
      // changes nothing, and leaves the sign-in to say what went wrong.
      guard answer is Object(o) else {
        let connected = Some(l.connected.unwrap_or(true))
        return (with_live({ ..l, connected, }), @cmd.none)
      }
      let connected = Some(!(o.get("connected") is Some(False)))
      let next = { ..l, apps: @wire.apps_of(answer), connected, }
      // The first available target is chosen until the owner chooses or a
      // session is bound to one.
      let free = l.id == "" && !l.chose
      (with_live(if free { settled(next) } else { next }), @cmd.none)
    }
    // The platform stays where the app has it.
    App(app) =>
      (
        with_live(settled({ ..l, app, status: "", })),
        @cmd.custom_cmd(_ => keep_app(app), kind=AfterRender),
      )
    Of(id, m) =>
      if id == l.id {
        live_update(s, m, send)
      } else {
        (s, @cmd.none)
      }
    Platform(platform) =>
      (with_live({ ..l, platform, chose: true, status: "", }), @cmd.none)
    Leave => {
      forget_session()
      let next = {
        ..no_live,
        app: l.app,
        platform: l.platform,
        chose: true,
        apps: l.apps,
        connected: l.connected,
        beat: l.beat,
      }
      (
        with_live(next),
        @cmd.batch([
          if l.id == "" {
            @cmd.none
          } else {
            call(l, "close", "{}", t => Stated(t), send)
          },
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
      // What the owner wrote in the session before this one is still here,
      // on the scene this one starts again.
      let l = {
        ..no_live,
        id: opened.id,
        token: opened.token,
        frame: l.frame,
        text: l.text,
        notes: l.notes,
        adrift: !l.notes.is_empty(),
        captured: l.captured,
        context: l.context,
        discussion: l.discussion,
        copied: l.copied,
        sent: l.sent,
        destination: l.destination,
        status: if l.notes.is_empty() {
          ""
        } else {
          "场景从头开始了，标注还在：核对位置后再发送"
        },
        app: opened.app.id,
        app_name: opened.app.name,
        platform: @review.target_key(opened.target),
        runtime: opened.runtime,
        apps: l.apps,
        connected: Some(true),
        beat: l.beat,
      }
      (
        with_live(l),
        @cmd.batch([
          @cmd.custom_cmd(_ => keep_app(l.app), kind=AfterRender),
          call(l, "scenarios", "", t => Listed(t), send),
          refresh(l),
          send(Lived(Poll)),
        ]),
      )
    }
    Poll => {
      let l = { ..l, beat: l.beat + 1, }
      live_update(with_live(l), Beat(l.beat), send)
    }
    // While the page shows, the state is read twice a second; a new frame
    // is fetched only when the state names one. With no session the targets
    // are read again, as providers start and stop.
    Beat(beat) =>
      if s.page != Live || beat != l.beat {
        (s, @cmd.none)
      } else {
        let (read, wait) = if l.id == "" {
          (discovery(send), 2000)
        } else {
          (call(l, "state", "", t => Stated(t), send), 500)
        }
        let next = @cmd.delay(send(Lived(Beat(beat))), wait)
        (s, @cmd.batch([read, next]))
      }
    Stated(body) => {
      let stated = @wire.answer_of(body)
      // The server has the session no more, as after it was swapped for
      // another version: what it showed and the notes stay, to go on from
      // (ADR 0017).
      if stated.ended {
        let next = {
          ..l,
          id: "",
          token: "",
          status: stated.error,
          busy: false,
          queued: false,
          drawing: None,
          target: "",
          chose: true,
        }
        return (with_live(next), @cmd.none)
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
        app_name: stated.app.name,
        platform: @review.target_key(stated.target),
        runtime: stated.runtime,
        annotation: stated.annotation,
      }
      // A frozen frame stays as the notes were made on it.
      if frozen(l) && !l.adrift {
        return (with_live(next), @cmd.none)
      }
      let fetches = []
      if state.frame != l.shown {
        fetches.push(
          @cmd.perform(url => send(Lived(Of(l.id, Framed(url)))), () => {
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
    // A scroll container scrolls by most of its height, in whole points.
    Scroll(id, way) => {
      let height = match
        l.controls.iter().find_first(c => c.semantic == id).map(c => c.rect) {
        Some(Some(r)) => r.height
        _ => 0.0
      }
      let dy = way * Double::max(1.0, (height * 0.8).round()).to_int()
      act(l, { "kind": "scroll", "semanticId": id, "dx": 0, "dy": dy })
    }
    // The first press freezes the frame; a press while the app is busy, or
    // where it cannot be annotated, does nothing.
    Press(x, y) => {
      guard l.annotation == "" && l.frame != "" && !l.busy && l.drawing is None else {
        return (s, @cmd.none)
      }
      let drawing = {
        x: clamp(x),
        y: clamp(y),
        width: 0,
        height: 0,
        text: "",
        token: "",
      }
      (with_live({ ..l, drawing: Some(drawing), }), @cmd.none)
    }
    Drag(x, y) =>
      match l.drawing {
        Some(d) =>
          (
            with_live({
              ..l,
              drawing: Some({
                ..d,
                width: clamp(x) - d.x,
                height: clamp(y) - d.y,
              }),
            }),
            @cmd.none,
          )
        None => (s, @cmd.none)
      }
    Release(x, y) => {
      guard l.drawing is Some(d) else { return (s, @cmd.none) }
      let note = { ..shaped(d, clamp(x), clamp(y), l.state), token: uuid(), }
      (
        with_live({
          ..l,
          drawing: None,
          notes: [..l.notes, note],
          adrift: l.adrift && l.id == "",
        }),
        @cmd.custom_cmd(_ => focus_note(l.notes.length()), kind=AfterRender),
      )
    }
    Write(i, text) => {
      let notes = l.notes.mapi((j, n) => if i == j { { ..n, text, } } else { n })
      (with_live({ ..l, notes, }), @cmd.none)
    }
    Drop(i) => {
      let notes = l.notes.copy()
      if i >= 0 && i < notes.length() {
        notes.remove(i) |> ignore
      }
      (with_live(thawed({ ..l, notes, })), @cmd.none)
    }
    Discard => (with_live(thawed({ ..l, notes: [], })), @cmd.none)
    // Every note goes in one filing, of the frame they were made on.
    Deliver => {
      guard ready(l) else { return (s, @cmd.none) }
      let notes = l.notes.map(n => {
        let note : Json = {
          "x": n.x,
          "y": n.y,
          "width": n.width,
          "height": n.height,
          "text": n.text.trim().to_owned(),
          "token": n.token,
        }
        note
      })
      let body : Json = {
        "frame": l.shown,
        "version": l.captured,
        "notes": Json::array(notes),
      }
      (
        with_live({ ..l, busy: true, status: "", }),
        call(l, "annotate", body.stringify(), t => Delivered(t), send),
      )
    }
    // Filed, the frame goes live again; refused, the notes stay to send
    // again or discard.
    Delivered(body) => {
      let answer = @wire.parsed(body)
      let ids = match answer {
        Object(o) if o.get("annotations") is Some(Array(ids)) =>
          ids.filter_map(id => {
            guard id is Number(n, ..) else { None }
            Some(n.to_int())
          })
        _ => []
      }
      if ids.is_empty() {
        let why = @wire.answer_of(body).error
        return (
          with_live({
            ..l,
            busy: false,
            status: "未发送：" +
            (if why == "" { "请求被拒绝" } else { why }),
          }),
          @cmd.none,
        )
      }
      let field = (key : String) => {
        match answer {
          Object(o) if o.get(key) is Some(String(v)) => v
          _ => ""
        }
      }
      let destination = if field("checkout") == "" {
        "\{field("project")} 未绑定，绑定后投递"
      } else {
        "投递到 Factorium · \{field("checkout")}"
      }
      let next = thawed({ ..l, busy: false, notes: [], sent: ids, destination, })
      (
        with_live(next),
        @cmd.batch([refresh(next), fetch_library(send, query=wanted(s))]),
      )
    }
    // The selection, with the words written on it, is handed over; the
    // frame stays frozen, for «发反馈» on the same capture.
    Hand => {
      guard selected(l) else { return (s, @cmd.none) }
      let marks = l.notes.map(n => {
        let mark : Json = {
          "x": n.x,
          "y": n.y,
          "width": n.width,
          "height": n.height,
          "text": n.text.trim().to_owned(),
        }
        mark
      })
      let body : Json = {
        "frame": l.shown,
        "version": l.captured,
        "marks": Json::array(marks),
      }
      (
        with_live({ ..l, busy: true, status: "", copied: false, }),
        call(l, "context", body.stringify(), t => Handed(t), send),
      )
    }
    Handed(body) => {
      guard @wire.parsed(body) is Object(o) &&
        o.get("markdown") is Some(String(markdown)) else {
        let why = @wire.answer_of(body).error
        return (
          with_live({
            ..l,
            busy: false,
            status: "未复制：" +
            (if why == "" { "请求被拒绝" } else { why }),
          }),
          @cmd.none,
        )
      }
      let number = (key : String) => {
        match o.get(key) {
          Some(Number(n, ..)) => n.to_int()
          _ => 0
        }
      }
      (
        with_live({
          ..l,
          busy: false,
          adrift: false,
          captured: number("version"),
          discussion: number("discussion"),
          context: markdown,
        }),
        @cmd.batch([
          @cmd.perform(ok => send(Lived(Pasted(ok))), () => {
            copy(markdown).wait() catch {
              _ => false
            }
          }),
          fetch_library(send, query=wanted(s)),
        ]),
      )
    }
    Pasted(copied) => (with_live({ ..l, copied, }), @cmd.none)
    Scene(_) if frozen(l) || l.id == "" => (s, @cmd.none)
    Scene(verb) =>
      (
        with_live({ ..l, busy: true, target: "", }),
        call(l, verb, "{}", t => Done(verb, t), send),
      )
    // The highlight and the count follow the click at once; the session
    // switches now, or once the action running ends.
    Pick(_) if frozen(l) || l.id == "" => (s, @cmd.none)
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
        _ => ""
      }
      // A switch chosen meanwhile starts the scene again.
      if l.queued {
        let next = { ..l, status, queued: false, target: "", }
        return (
          with_live(next),
          @cmd.batch([refresh(l), switch_to(next, send)]),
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
/// Whether the frame is frozen: a note is being drawn on it, or waits to be
/// sent.
fn frozen(l : Live) -> Bool {
  !l.notes.is_empty() || l.drawing is Some(_)
}

///|
/// Whether the session takes a command now: it goes on, and none is under
/// way.
fn idle(l : Live) -> Bool {
  l.id != "" && !l.busy
}

///|
/// Whether the session the page shows has ended, its last frame and the
/// notes on it still here to go on from.
fn ended(l : Live) -> Bool {
  l.id == "" && l.state.scenario != ""
}

///|
/// The frame as it goes live again: its capture, context and discussion
/// were of the frozen frame, once its notes are gone.
fn thawed(l : Live) -> Live {
  guard l.notes.is_empty() else { return l }
  {
    ..l,
    captured: 0,
    context: "",
    discussion: 0,
    copied: false,
    adrift: false,
  }
}

///|
/// Whether the selection can be handed over: there is one, and nothing
/// else is under way. Its words are optional.
fn selected(l : Live) -> Bool {
  !l.notes.is_empty() && idle(l) && l.drawing is None
}

///|
/// Whether the notes can be sent: there are some, each has words, and
/// nothing else is under way.
fn ready(l : Live) -> Bool {
  selected(l) && l.notes.iter().all(n => @review.valid_note(n.text))
}

///|
/// A fraction of the frame, kept on it: a pointer can leave the frame while
/// it draws.
fn clamp(f : Double) -> Double {
  Double::min(1.0, Double::max(0.0, f))
}

///|
/// The note a press at `d` released at `x`, `y` makes: a point where the
/// pointer moved less than a few scene points, else the box between the
/// two, from its top left.
fn shaped(
  d : LiveNote,
  x : Double,
  y : Double,
  state : @wire.State,
) -> LiveNote {
  let (w, h) = (Double::max(state.width, 1.0), Double::max(state.height, 1.0))
  if ((x - d.x) * w).abs() < 6.0 && ((y - d.y) * h).abs() < 6.0 {
    return { ..d, width: 0, height: 0, }
  }
  let (left, top) = (Double::min(d.x, x), Double::min(d.y, y))
  { ..d, x: left, y: top, width: (x - d.x).abs(), height: (y - d.y).abs(), }
}

///|
/// Puts the cursor in the field of the note at `index`, the one just made.
extern "js" fn focus_note(index : Int32) -> Unit =
  #| index => document.querySelectorAll('.annotate input')[index]?.focus({preventScroll: true})

///|
/// Goes to `hash` in this page, as a link would: the page follows it.
extern "js" fn follow(hash : String) -> Unit =
  #| hash => { location.hash = hash }

///|
/// Whether a button or a finger is down as the pointer moves.
extern "js" fn pressed(e : @dom.MouseEvent) -> Bool =
  #| e => e.buttons !== 0

///|
/// Keeps the pointer on the frame while it draws, and keeps the browser
/// from dragging the picture.
extern "js" fn hold_pointer(e : @dom.MouseEvent) -> Unit =
  #| e => { e.preventDefault(); try { e.currentTarget.setPointerCapture(e.pointerId) } catch {} }

///|
fn live_page(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  let l = s.live
  let say = if l.status == "" {
    @h.fragment([])
  } else {
    @h.p(class="status", l.status)
  }
  // Without a provider there is nothing to go on with but unsent notes.
  if l.connected == Some(false) && !(ended(l) && frozen(l)) {
    return @h.section(class="live", [
      @h.h2("现场"),
      say,
      @h.p(
        class="unconnected",
        "这个 Moonlight 还没有接 App，现场打不开，也无需登录。启动一个：tide-xcode live <dir>，<dir> 是 App 的目录；它登记后几秒内出现在这里，Moonlight 不用重启。不登记的提供方，用 moonlight serve --provider http://127.0.0.1:PORT 重新启动来接，PORT 是它打印的端口。",
      ),
    ])
  }
  if l.id == "" && !ended(l) {
    return @h.section(class="live", [
      @h.h2("现场"),
      @h.p(
        "在本机的场景提供方上看 App 并标注：右侧操作 App，切换场景和外观，点按、输入、滚动、重载；在画面上点一下放一个点、拖一下画一个框，写下意见后一起发送给代理。只有你用通行密钥打开的会话听你的；代理各自开自己的会话。",
      ),
      @h.p(
        "选 App，再选目标平台：会话开在这个 App 真机运行该平台的提供方上，整个会话不变。没有这样的宿主就不开，模拟器、虚拟机和 Mac 上的兼容模式都不能代替。",
      ),
      apps(l, send),
      platforms(l, send),
      say,
      sign_in(l, "用通行密钥开始", send),
    ])
  }
  let current = @review.variant_label(l.state.variant)
  // The frame is only looked at and annotated (ADR 0009): a press there
  // never reaches the app, and the wheel over it pans the picture in the
  // browser.
  let attrs = @h.Attrs::build()
  if l.annotation == "" {
    attrs
    .on_pointerdown(e => {
      hold_pointer(e)
      send(Lived(Press(fraction(e, true), fraction(e, false))))
    })
    // A click's up can arrive before the page draws its down: the update,
    // not the drawn page, knows whether a note is being drawn.
    .on_pointermove(e => {
      guard pressed(e) else { return @cmd.none }
      send(Lived(Drag(fraction(e, true), fraction(e, false))))
    })
    .on_pointerup(e => {
      send(Lived(Release(fraction(e, true), fraction(e, false))))
    })
    |> ignore
  }
  let width = l.state.width
  let mark = (n : LiveNote, number) => {
    marker(n.x, n.y, n.width, n.height, number)
  }
  let marks = l.notes.mapi((i, n) => mark(n, (i + 1).to_string()))
  if l.drawing is Some(d) {
    marks.push(mark(shaped(d, d.x + d.width, d.y + d.height, l.state), ""))
  }
  @h.section(class="live", [
    @h.div(class="line", [
      @h.h2("现场"),
      @h.span(class="identity", [
        @h.strong(class="app-name", l.app_name),
        @h.text(
          " · \{l.state.scenario} · \{current} · 第 \{l.state.frame} 帧",
        ),
      ]),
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
          "未绑定平台：标注的画面只作历史，不能认可，意见照常投递",
        )
      } else {
        @h.fragment([])
      },
      @h.button(
        class="leave",
        disabled=l.busy,
        on_click=send(Lived(Leave)),
        "换 App 或平台",
      ),
    ]),
    say,
    go_on(l, send),
    @h.div(class="stage", [
      scenes(l, send),
      // The frame pans here, in the browser; the app scrolls from the
      // console.
      @h.div(class="scene", [
        @h.div(
          class="screen" + active(frozen(l)),
          attrs~,
          [
            if l.frame == "" {
              @h.div(class="empty", "载入画面…")
            } else {
              @h.img(src=l.frame, alt="现场画面", width=width.to_int())
            },
            ..marks,
          ],
        ),
      ]),
      @h.aside(class="console", [
        steps(l.at, l.variants.length(), send),
        annotate(l, send),
        @h.div(class="line", [
          @h.button(
            class="reload",
            disabled=!idle(l) || frozen(l),
            on_click=send(Lived(Scene("reload"))),
            "重载",
          ),
          @h.button(
            class="reset",
            disabled=!idle(l) || frozen(l),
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
                disabled=!idle(l) || frozen(l) || c.has("disabled"),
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
          @h.button(
            type_="submit",
            disabled=l.target == "" || !idle(l) || frozen(l),
            "输入",
          ),
        ]),
        scrolls(l, send),
        @h.button(
          class="export",
          disabled=l.id == "",
          on_click=send(Lived(Export)),
          "导出录制给 trot-cli",
        ),
      ]),
    ]),
  ])
}

///|
/// The button of the passkey's sign-in, which opens a session once the
/// app and the target chosen have a host.
fn sign_in(l : Live, text : String, send : @cmd.Emit[Msg]) -> @h.Html {
  @h.button(
    class="start",
    disabled=l.busy ||
      l.connected is None ||
      (!l.apps.is_empty() && picked(l) is None) ||
      (l.platform != "" && !(chosen(l) is Some({ available: true, .. }))),
    on_click=send(Lived(Start)),
    text,
  )
}

///|
/// How to go on from a session that ended under the page: one sign-in,
/// back to the same scene.
fn go_on(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  guard ended(l) else { return @h.fragment([]) }
  let kept = if l.notes.is_empty() {
    ""
  } else {
    "，没发出的 \{l.notes.length()} 条标注还在"
  }
  @h.div(class="resume", [
    @h.p(
      "Moonlight 换了新版本，或提供方重新启动了。继续会回到 \{l.app_name} · \{l.state.scenario} · \{@review.variant_label(l.state.variant)}\{kept}。",
    ),
    sign_in(l, "用通行密钥继续", send),
  ])
}

///|
/// The notes of the frozen frame, each its number and its field, with
/// «发送» and «放弃»; before any, how to make one, or why this session
/// cannot be annotated; after a filing, the link to the notes it filed.
fn annotate(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  if l.annotation != "" {
    return @h.div(class="annotate", [@h.p(class="remedy", l.annotation)])
  }
  if l.notes.is_empty() {
    let sent = if l.sent.is_empty() {
      @h.fragment([])
    } else {
      @h.p(class="sent", [
        @h.button(
          type_="button",
          class="view",
          on_click=@cmd.custom_cmd(
            _ => {
              follow(
                "#page=feedback&notes=" +
                l.sent.map(i => i.to_string()).join(","),
              )
            },
            kind=AfterRender,
          ),
          "已发送 · \{l.sent.length()} 条 → 查看",
        ),
        @h.small(l.destination),
      ])
    }
    return @h.div(class="annotate", [
      sent,
      @h.p(
        class="hint",
        "在画面上点一下放一个点，拖一下画一个框：画面会定格，可以标好几处。复制上下文交给你自己的代理讨论，或写好意见发反馈给 Factorium。",
      ),
    ])
  }
  // Enter copies the context, the default; «发反馈» files the notes.
  @h.form(class="annotate", on_submit=send(Lived(Hand)), [
    @h.ol(
      l.notes.mapi((i, n) => {
        @h.li([
          @h.b((i + 1).to_string()),
          @h.input(
            value=n.text,
            maxlength=500,
            placeholder=if n.width == 0.0 {
              "这一点的问题"
            } else {
              "这一块的问题"
            },
            on_input=send.map(t => Lived(Write(i, t))),
          ),
          @h.button(
            type_="button",
            class="drop",
            title="删掉这条",
            on_click=send(Lived(Drop(i))),
            "×",
          ),
        ])
      }),
    ),
    if l.context == "" {
      @h.fragment([])
    } else if l.copied {
      @h.p(class="copied", [
        @h.strong("已复制"),
        @h.small(
          "讨论 #\{l.discussion} · 版本 \{l.captured}：粘贴给你的代理，它会把方案、决定和改动记回这里",
        ),
      ])
    } else {
      @h.div(class="copied", [
        @h.small("剪贴板不可用，请手动复制："),
        @h.code(class="context", l.context),
      ])
    },
    @h.div(class="line", [
      @h.button(
        type_="button",
        class="discard",
        disabled=l.busy,
        on_click=send(Lived(Discard)),
        "放弃",
      ),
      @h.button(
        type_="button",
        class="deliver",
        disabled=!ready(l),
        on_click=send(Lived(Deliver)),
        "发反馈",
      ),
      @h.button(
        type_="submit",
        class="hand",
        disabled=!selected(l),
        "复制上下文",
      ),
    ]),
  ])
}

///|
/// A row for each scroll container of the scene, with ↑ and ↓ that scroll
/// it in the app.
fn scrolls(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  let rows = l.controls.filter(c => c.has("scrollable") && c.semantic != "")
  guard !rows.is_empty() else { return @h.fragment([]) }
  @h.ul(
    class="scrolls",
    rows.map(c => {
      let arrow = (way, class, title, text) => {
        @h.button(
          class~,
          title~,
          disabled=!idle(l) || frozen(l),
          on_click=send(Lived(Scroll(c.semantic, way))),
          text,
        )
      }
      @h.li([
        @h.span([@h.span(c.label), @h.small(c.semantic)]),
        arrow(-1, "up", "向上滚动", "↑"),
        arrow(1, "down", "向下滚动", "↓"),
      ])
    }),
  )
}

///|
/// The app the next session opens on: the only one there is, else the one
/// chosen last, here or before, none while it does not run. One that goes on
/// from an ended session opens on that one's app alone (ADR 0017).
fn picked(l : Live) -> @wire.App? {
  match l.apps {
    [one] if !ended(l) => Some(one)
    apps => apps.iter().find_first(a => a.id == l.app)
  }
}

///|
/// The app to open a session on, where there are several; none is chosen for
/// an owner who never chose one that runs.
fn apps(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  let app = picked(l)
  match l.apps {
    [] => @h.fragment([])
    [one] => @h.p(class="app-name", one.name)
    several => {
      let options = several.map(a => {
        @h.option(value=a.id, selected=app is Some(p) && p.id == a.id, a.name)
      })
      if app is None {
        options.insert(
          0,
          @h.option(value="", selected=true, "选一个 App…"),
        )
      }
      @h.div(class="platforms", [
        @h.select(
          class="app-choice",
          disabled=l.busy,
          on_change=send.map(id => Lived(App(id))),
          options,
        ),
      ])
    }
  }
}

///|
/// The platform chosen as it stands in the app chosen: kept where the app has
/// it, or where the owner chose none, else the first the app has.
fn settled(l : Live) -> Live {
  guard picked(l) is Some(app) else { return l }
  let available = app.targets.filter(t => t.available)
  let keep = (l.chose && l.platform == "") ||
    available.iter().any(t => t.key == l.platform)
  match available {
    [first, ..] if !keep => { ..l, platform: first.key, }
    _ => l
  }
}

///|
/// The body of the request that opens a session: the chosen app, and
/// the chosen row's target, which carries the opt-in where it needs it (ADR
/// 0008); the chosen key's target for a row no provider listed; none for
/// none chosen. After an ended session, its app, whether or not it is listed
/// yet, and the scene it showed, to start at.
fn start_body(l : Live) -> Json {
  let body : Map[String, Json] = Map([])
  if ended(l) {
    body["app"] = Json::string(l.app)
    body["scenario"] = Json::string(l.state.scenario)
    body["variant"] = l.state.variant
  } else if picked(l) is Some(app) {
    body["app"] = Json::string(app.id)
  }
  if l.platform != "" {
    body["target"] = match chosen(l) {
      Some({ target, .. }) if target is Object(_) => target
      _ => @review.target_of_key(l.platform)
    }
  }
  Json::object(body)
}

///|
/// The chosen target's row of `/live/targets`, none for none chosen or one
/// no provider listed.
fn chosen(l : Live) -> @wire.Target? {
  guard l.platform != "" else { return None }
  guard picked(l) is Some(app) else { return None }
  app.targets.iter().find_first(t => t.key == l.platform)
}

///|
/// The chosen app's targets to open a session for, and, for one no runtime serves, why
/// and what to connect.
fn platforms(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  let targets = match picked(l) {
    Some(app) => app.targets
    None if l.apps.is_empty() => []
    None => return @h.fragment([])
  }
  let options = [
    @h.option(
      value="",
      selected=l.platform == "",
      "不绑定平台（标注的画面只作历史）",
    ),
    ..targets.map(t => {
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
/// way; the one chosen otherwise. The row chosen stays while it names that
/// scene, so a list with two equal variants keeps the owner's place.
fn scene_at(l : Live, state : @wire.State) -> Int32 {
  guard !l.busy && !l.queued else { return l.at }
  let names = (v : @wire.Variant) => {
    v.scenario == state.scenario && v.variant == state.variant
  }
  if l.variants.get(l.at) is Some(v) && names(v) {
    return l.at
  }
  l.variants.search_by(names).unwrap_or(l.at)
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
  let groups : Array[Array[@h.Html]] = []
  for i, v in l.variants {
    if i == 0 || l.variants[i - 1].scenario != v.scenario {
      groups.push([@h.small(v.title)])
    }
    groups[groups.length() - 1].push(
      @h.button(
        class="pick" + active(i == l.at),
        on_click=send(Lived(Pick(i))),
        @review.variant_label(v.variant),
      ),
    )
  }
  @h.aside(class="rail", groups.map(g => @h.div(class="scenario", g)))
}
