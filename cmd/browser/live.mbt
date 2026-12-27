///|
/// 现场 as this tab shows it: the owner's live session, the apps and scenes
/// to go to, and the notes made so far, which outlive the session they were
/// made in (ADR 0018).
#derive(Eq)
priv struct Live {
  /// The session, "" for none.
  id : String
  token : String
  /// The SceneState last read: scenario, variant, generation and frame.
  state : @wire.State
  /// The picture shown of the app, an object URL of this tab, the number of
  /// its frame, and the number of the frame asked for last.
  picture : String
  pictured : Int32
  shown : Int32
  controls : Array[@wire.Control]
  variants : Array[@wire.Variant]
  /// The variant shown, as the list marks it: the last one chosen, or the
  /// scene's own.
  at : Int32
  /// A switch to `at` waits for the action running: clicks while busy
  /// switch once, to the last one.
  queued : Bool
  busy : Bool
  /// What changed the scene, said until the next change: a reload, a
  /// reset, a lost scene, a refusal.
  status : String
  /// Why this session cannot be annotated, "" when it can: the provider
  /// serves a profile older than 1.4.
  annotation : String
  /// The runtime the provider renders the session on, `null` when unknown.
  runtime : Json
  /// The app shown, or the one chosen last, here or before, which the next
  /// session opens on while it runs; and its name.
  app : String
  app_name : String
  /// The target the session is bound to or opens for: `ios/iphone`, or ""
  /// for none (ADR 0007).
  platform : String
  /// The apps `/live/targets` offers, each with its targets.
  apps : Array[@wire.App]
  /// Whether this serve has a provider to open a session on: none until
  /// `/live/targets` answers.
  connected : Bool?
  /// The round of polls that goes on: a newer one ends the older.
  beat : Int32
  /// The polls made in this round: every fourth reads the apps.
  ticks : Int32
  /// The opening of a session that goes on: a newer one drops the older's.
  round : Int32
  /// Whether this page asked if the owner is signed in, and whether they are.
  asked : Bool
  entered : Bool
  /// The search, and every app's scenes it looks through: none until asked.
  find : String
  scenes : Array[@wire.Scenes]?
  /// The scene to show once the session lists its own, "" for its first.
  want : String
  /// Where the link opened leads, until the page is there.
  link : @wire.Place?
  /// The scene of the session that ended, which this one was asked to go
  /// on at: its id, its title and its variant; none for a session opened
  /// afresh.
  back : @wire.Variant?
  /// The platform the owner chose last, and the facets (`facets`) of the
  /// variant they chose, each "" until they do: both stay as the app or the
  /// scene changes, for one that has them.
  device : String
  wish : Array[String]
  /// 操作 App: the frame acts on the app. Otherwise it takes notes, and
  /// nothing reaches the app.
  operating : Bool
  /// Where the pointer went down on the frame in 操作 App.
  down : (Double, Double)?
  /// The wheel not yet sent: where, and how far.
  wheel : Wheel?
  /// What the last press did, and whether it named no change, which the
  /// picture after it judges.
  pressed : String
  quiet : Bool
  /// The field last pressed, where typing goes, and what is typed.
  target : String
  text : String
  /// The frames marked, the notes on them in the order made, and the note
  /// the pointer is drawing now.
  marked : Array[Marked]
  notes : Array[LiveNote]
  drawing : LiveNote?
  /// The marked frame shown in place of the app's, 0 for the app's; and the
  /// id the next one gets.
  viewing : Int32
  next : Int32
  /// The answers a sending waits for.
  sending : Int32
  /// The notes the last «发反馈» filed, for the link to them in 反馈, and
  /// the projects they belong to.
  sent : Array[Int32]
  saved_projects : Array[String]
  /// The contexts «复制上下文» got so far, by their frame; then the whole it
  /// copied, its discussions, and whether the clipboard took it.
  parts : Array[(Int32, String)]
  context : String
  discussions : Array[Int32]
  copied : Bool
}

///|
/// The wheel at a point of the frame, in fractions of it, by scene points.
#derive(Eq)
priv struct Wheel {
  x : Double
  y : Double
  dx : Double
  dy : Double
}

///|
let no_live : Live = {
  id: "",
  token: "",
  state: @wire.no_state,
  picture: "",
  pictured: 0,
  shown: 0,
  controls: [],
  variants: [],
  at: 0,
  queued: false,
  busy: false,
  status: "",
  annotation: "",
  runtime: Json::null(),
  app: "",
  app_name: "",
  platform: "",
  apps: [],
  connected: None,
  beat: 0,
  ticks: 0,
  round: 0,
  asked: false,
  entered: false,
  find: "",
  scenes: None,
  want: "",
  link: None,
  back: None,
  device: "",
  wish: ["", "", "", "", ""],
  operating: false,
  down: None,
  wheel: None,
  pressed: "",
  quiet: false,
  target: "",
  text: "",
  marked: [],
  notes: [],
  drawing: None,
  viewing: 0,
  next: 1,
  sending: 0,
  sent: [],
  saved_projects: [],
  parts: [],
  context: "",
  discussions: [],
  copied: false,
}

///|
/// Whether the session the page shows has ended, its last frame still here
/// to go on from (ADR 0017).
fn Live::ended(l : Live) -> Bool {
  l.id == "" && l.state.scenario != ""
}

///|
/// `l` with no session, going to `app` on `platform`: the choices and the
/// notes stay.
fn Live::outside(l : Live, app : @wire.App?, platform : String) -> Live {
  {
    ..l,
    id: "",
    token: "",
    state: @wire.no_state,
    picture: "",
    pictured: 0,
    shown: 0,
    controls: [],
    variants: [],
    at: 0,
    queued: false,
    busy: false,
    status: "",
    annotation: "",
    runtime: Json::null(),
    app: app.map(a => a.id).unwrap_or(l.app),
    app_name: app.map(a => a.name).unwrap_or(l.app_name),
    platform,
    down: None,
    wheel: None,
    pressed: "",
    quiet: false,
    target: "",
    text: "",
  }
}

///|
priv enum LiveMsg {
  /// Opens a session, the owner signed in first.
  Start
  /// Whether the owner is signed in already, or this tab has a session.
  Known(Bool)
  /// Whether the owner is signed in, and what opening a session answered, in
  /// the round that asked.
  Entered(Int32, Bool, String)
  /// Starts polling, in a new round; the next poll of a round.
  Poll
  Beat(Int32)
  Stated(String)
  /// The picture of the app: its frame's number, its URL, and whether it is
  /// the picture before it, byte for byte.
  Framed(Int32, String, Bool)
  Inspected(String)
  Listed(String)
  /// The apps the providers show, each with its targets.
  Discovered(String)
  /// Looks through every app's scenes for these words.
  Find(String)
  Catalogue
  Catalogued(String)
  /// Goes to this app, at this scene or at its first for "".
  App(String, String)
  /// Goes to this platform, or this scene, of the app shown.
  Platform(String)
  Scene(String)
  /// The variant of the scene shown with this value of this facet.
  Facet(Int32, String)
  /// Reload or reset the scene.
  Renew(String)
  Done(String, String)
  /// 操作 App on or off.
  Operate(Bool)
  /// The pointer went down on the frame, moved, and came up there, at these
  /// fractions of it; or was taken away.
  Press(Double, Double)
  Drag(Double, Double)
  Release(Double, Double)
  Abandon
  /// The wheel over the frame.
  Turn(Wheel)
  Acted(String)
  Type(String)
  Typed
  /// The marked frame of this id was held, or not: the answer.
  Holding(Int32, String)
  /// The text of the note at this index.
  Write(Int32, String)
  /// Drops the note at this index.
  Drop(Int32)
  Discard
  /// Shows the frame the note at this index was made on; the app's again.
  Return(Int32)
  Resume
  /// Files the notes; the answer for the notes of one marked frame.
  SaveNotes
  NotesSaved(Array[String], String)
  /// Copies the context of every note for the owner's own agent; the answer
  /// for one marked frame, and whether the clipboard took the whole.
  Hand
  Handed(Int32, String)
  Pasted(Bool)
  Export
  /// Copies the link to what is shown, and whether the clipboard took it.
  Link
  Linked(Bool)
  /// What the session of this id answered, dropped once another is open.
  Of(String, LiveMsg)
}

///|
/// This tab's live session, kept across a reload of the page, or "".
extern "js" fn kept_session() -> String =
  #| () => sessionStorage.getItem('moonlight-live') || ''

///|
/// Keeps the session of this JSON for this tab, or forgets it for "".
extern "js" fn keep_session(text : String) -> Unit =
  #| text => text ? sessionStorage.setItem('moonlight-live', text) : sessionStorage.removeItem('moonlight-live')

///|
/// Opens a live session as the signed-in owner. Answers the session's JSON,
/// or `{"error": …}`.
extern "js" fn open_session(body : String) -> @js.Promise[String] =
  #| body => fetch('/live', {method: 'POST', headers: {'X-Moonlight': 'live'}, body})
  #|   .then(async r => (await r.text()) || JSON.stringify({error: '无法连接提供方'}))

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
/// Resumes this tab's session, unless `fresh` or it is not of where `link`
/// leads, or opens one, the owner signed in with the passkey first unless
/// this browser still is. Answers whether they are, and the session's JSON,
/// or `{"error": …}`; with no `body`, it only signs in and answers "".
async fn live_open(
  body : String,
  link : @wire.Place?,
  fresh~ : Bool,
) -> (Bool, String) noraise {
  // Forgotten here, before it could be resumed in place of the one asked for.
  if fresh {
    keep_session("")
  }
  let kept = kept_session()
  if kept != "" && body != "" {
    if fits(kept, link) {
      return (true, kept)
    }
    keep_session("")
    let its = @wire.answer_of(kept)
    ignore(live_call(its.id, its.token, "close", "{}").wait()) catch {
      _ => ()
    }
  }
  let owner = signed_in().wait() catch { _ => false }
  if !owner {
    let why = ceremony("/owner/nonce", "/owner/session", "{}").wait() catch {
      _ => "通行密钥不可用"
    }
    guard why == "" else {
      return (false, ({ "error": why } : Json).stringify())
    }
  }
  guard body != "" else { return (true, "") }
  let opened = open_session(body).wait() catch {
    _ => ({ "error": "无法连接提供方" } : Json).stringify()
  }
  (true, opened)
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
/// The session's picture now, handed to `then`: its frame's number, an
/// object URL of this tab, and whether it is `previous`, byte for byte; no
/// call when none came.
extern "js" fn live_frame(
  id : String,
  token : String,
  previous : String,
  then : (Int32, String, Bool) -> Unit,
) -> Unit =
  #| async (id, token, previous, then) => {
  #|   try {
  #|     const r = await fetch('/live/' + id + '/frame', {headers: {'X-Moonlight-Live': token}})
  #|     if (!r.ok) return
  #|     const blob = await r.blob()
  #|     const bytes = async b => new Uint8Array(await b.arrayBuffer())
  #|     const before = previous ? await fetch(previous).then(p => p.blob()).then(bytes).catch(() => null) : null
  #|     const now = await bytes(blob)
  #|     const same = !!before && before.length === now.length && before.every((b, i) => b === now[i])
  #|     then(+r.headers.get('X-Moonlight-Frame') || 0, URL.createObjectURL(blob), same)
  #|   } catch {}
  #| }

///|
extern "js" fn revoke(url : String) -> Unit =
  #| url => { if (url) URL.revokeObjectURL(url) }

///|
/// Hands the recording to the owner as a file.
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
/// What a new state says happened to the scene shown: a new generation of
/// the same one is a reload. Another scene or variant was chosen, and says
/// nothing.
fn transition(before : @wire.State, after : @wire.State) -> String {
  if before.generation == 0 ||
    before.generation == after.generation ||
    before.scenario != after.scenario ||
    before.variant != after.variant {
    return ""
  }
  "App 重载了这个场景"
}

///|
/// What `path` answers, or "": the apps of `/live/targets`, or their scenes.
extern "js" fn live_read(path : String, ms : Int32) -> @js.Promise[String] =
  #| (path, ms) => fetch(path, {signal: AbortSignal.timeout(ms)}).then(r => r.ok ? r.text() : '').catch(() => '')

///|
/// Reads the apps and their targets into the page: a target an iOS app on a
/// Mac serves in compatibility mode among them, as the owner opted in (ADR
/// 0008).
fn discovery(send : @cmd.Emit[Msg]) -> @cmd.Cmd {
  @cmd.perform(t => send(Lived(Discovered(t))), () => {
    live_read("/live/targets?accept=compatibility", 8000).wait() catch {
      _ => ""
    }
  })
}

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
/// Reads the session's picture.
fn picture(l : Live, send : @cmd.Emit[Msg]) -> @cmd.Cmd {
  @cmd.custom_cmd(scheduler => {
    live_frame(l.id, l.token, l.picture, (number, url, same) => {
      scheduler.add(send(Lived(Of(l.id, Framed(number, url, same)))))
    })
  })
}

///|
/// Runs `effect` once the page shows what led to it.
fn then(effect : () -> Unit) -> @cmd.Cmd {
  @cmd.custom_cmd(_ => effect(), kind=AfterRender)
}

///|
/// Goes to `app` on the platform the owner chose last, or the first it has,
/// at the scene `want`. The session is the same one where both are its own;
/// else this one ends and another opens, or, for an owner not signed in, is
/// only chosen.
fn Live::go(
  l : Live,
  app : @wire.App,
  want : String,
  send : @cmd.Emit[Msg],
) -> (Live, @cmd.Cmd) {
  let platform = settled(app, l.device)
  let keep = then(() => keep_app(app.id))
  if l.id != "" && l.app == app.id && l.platform == platform {
    let row = nearest(l.variants, want, l.wish)
    guard row is Some(at) && at != l.at else {
      return ({ ..l, link: None, viewing: 0, }, keep)
    }
    let (next, cmd) = { ..l, viewing: 0, }.pick(at, send)
    return (next, @cmd.batch([keep, cmd]))
  }
  // An open under way, a sign-in's among it, is of the app left: it is not
  // waited for any more.
  let next = {
    ..l.outside(Some(app), platform),
    want,
    link: None,
    viewing: 0,
    round: l.round + 1,
  }
  let (next, cmd) = l.leave(next, send)
  (next, @cmd.batch([keep, cmd]))
}

///|
/// Ends the session of `l`, if any, and opens the one of `next`, where the
/// owner is signed in and its app runs.
fn Live::leave(
  l : Live,
  next : Live,
  send : @cmd.Emit[Msg],
) -> (Live, @cmd.Cmd) {
  let close = if l.id == "" {
    @cmd.none
  } else {
    call(l, "close", "{}", t => Stated(t), send)
  }
  let (next, cmd) = if next.entered && !next.waiting() {
    next.enter(send, fresh=true)
  } else {
    (next, @cmd.none)
  }
  // Its picture goes with it, but for one a marked frame shows.
  let gone = if l.marked.iter().any(f => f.picture == l.picture) {
    @cmd.none
  } else {
    then(() => revoke(l.picture))
  }
  (next, @cmd.batch([close, gone, cmd]))
}

///|
/// Opens a session on the app and the platform chosen, or goes on with this
/// tab's unless `fresh`; while the app is waited for, only signs in.
fn Live::enter(
  l : Live,
  send : @cmd.Emit[Msg],
  fresh~ : Bool = false,
) -> (Live, @cmd.Cmd) {
  let round = l.round + 1
  let body = if l.waiting() { "" } else { start_body(l).stringify() }
  (
    { ..l, busy: true, status: "", asked: true, round, },
    @cmd.perform(
      (a : (Bool, String)) => send(Lived(Entered(round, a.0, a.1))),
      () => live_open(body, l.link, fresh~),
    ),
  )
}

///|
/// Shows the variant at row `at`: now, or once the action running ends, and
/// says `status` of it.
fn Live::pick(
  l : Live,
  at : Int32,
  send : @cmd.Emit[Msg],
  status~ : String = "",
) -> (Live, @cmd.Cmd) {
  let l = { ..l, at, link: None, status, }
  let seen = then(() => reveal(".tree .scene.active"))
  if l.busy {
    return ({ ..l, queued: true, }, seen)
  }
  l.unqueued(seen, send)
}

///|
/// Switches the app to the variant chosen, beside `also`.
fn Live::unqueued(
  l : Live,
  also : @cmd.Cmd,
  send : @cmd.Emit[Msg],
) -> (Live, @cmd.Cmd) {
  (
    { ..l, queued: false, busy: true, target: "", pressed: "", wheel: None, },
    @cmd.batch([also, switch_to(l, send)]),
  )
}

///|
fn live_update(
  s : Model,
  m : LiveMsg,
  send : @cmd.Emit[Msg],
) -> (Model, @cmd.Cmd) {
  let l = s.live
  let with_live = (live : Live) => { ..s, live, }
  let on = (next : (Live, @cmd.Cmd)) => (with_live(next.0), next.1)
  let refresh = (l : Live) => {
    @cmd.batch([
      call(l, "state", "", t => Stated(t), send),
      call(l, "inspect", "", t => Inspected(t), send),
    ])
  }
  // The one way anything reaches the app: an action at a time, and none but
  // in 操作 App.
  let act = (next : Live, body : Json) => {
    guard l.operating && !l.busy && l.id != "" else { return (s, @cmd.none) }
    (
      with_live({ ..next, busy: true, }),
      call(l, "act", body.stringify(), t => Acted(t), send),
    )
  }
  match m {
    Start => on(l.enter(send))
    // Signed in, the app chosen last opens by itself.
    Known(known) => {
      let l = { ..l, entered: l.entered || known, }
      guard known &&
        l.id == "" &&
        !l.busy &&
        picked(l) is Some(_) &&
        !l.waiting() else {
        return (with_live(l), @cmd.none)
      }
      on(l.enter(send))
    }
    Entered(round, entered, body) => {
      let opened = @wire.answer_of(body)
      let its = { ..no_live, id: opened.id, token: opened.token, }
      let made = opened.id != "" && opened.token != ""
      // The owner went elsewhere while it opened: it is never shown. Where
      // it signed them in, the app chosen since opens now, at its own first
      // scene, never at the one the app left showed.
      guard round == l.round else {
        let close = if made {
          call(its, "close", "{}", t => Stated(t), send)
        } else {
          @cmd.none
        }
        guard entered &&
          !l.entered &&
          l.id == "" &&
          !l.busy &&
          picked(l) is Some(_) &&
          !l.waiting() else {
          return (s, close)
        }
        let (next, cmd) = { ..l, entered: true, }.enter(send, fresh=true)
        return (with_live(next), @cmd.batch([close, cmd]))
      }
      guard made else {
        return (
          with_live({ ..l, busy: false, entered, status: opened.error, }),
          @cmd.none,
        )
      }
      let app : @wire.App = { ..opened.app, targets: [], }
      let back : @wire.Variant? = if l.ended() {
        let title = l.variants
          .iter()
          .find_first(v => v.scenario == l.state.scenario && v.title != "")
          .map(v => v.title)
          .unwrap_or(l.state.scenario)
        Some({ scenario: l.state.scenario, title, variant: l.state.variant, })
      } else {
        None
      }
      let next = {
        ..l.outside(Some(app), @review.target_key(opened.target)),
        id: opened.id,
        token: opened.token,
        runtime: opened.runtime,
        connected: Some(true),
        entered,
        back,
        wish: match back {
          Some(v) => facets(v.variant)
          None => l.wish
        },
      }
      (
        with_live(next),
        @cmd.batch([
          then(() => {
            keep_session(body)
            keep_app(app.id)
          }),
          call(next, "scenarios", "", t => Listed(t), send),
          refresh(next),
          // A provider that registers nothing is named by its session alone.
          discovery(send),
        ]),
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
      guard l.id == "" && !l.busy else { return (with_live(next), @cmd.none) }
      let next = match picked(next) {
        Some(app) =>
          {
            ..next,
            app: app.id,
            app_name: app.name,
            platform: if next.waiting() {
              l.device
            } else {
              settled(app, l.device)
            },
          }
        None => next
      }
      let waiting = next.waiting()
      // Why it did not open before is past once its app has gone.
      let next = if waiting && next.entered {
        { ..next, status: "", }
      } else {
        next
      }
      // The app waited for has come.
      if next.link is Some(_) && !waiting && next.entered && next.status == "" {
        return on(next.enter(send))
      }
      guard !l.asked && (!next.apps.is_empty() || waiting) else {
        return (with_live(next), @cmd.none)
      }
      (
        with_live({ ..next, asked: true, }),
        @cmd.perform(known => send(Lived(Known(known))), () => {
          let kept = kept_session()
          (!waiting && kept != "" && fits(kept, next.link)) ||
          (signed_in().wait() catch { _ => false })
        }),
      )
    }
    Find(find) => (with_live({ ..l, find, }), @cmd.none)
    // Each app is asked once, by the first search: it opens a session of
    // every one.
    Catalogue => {
      guard l.entered && l.scenes is None else { return (s, @cmd.none) }
      (
        with_live({ ..l, scenes: Some([]), }),
        @cmd.perform(t => send(Lived(Catalogued(t))), () => {
          live_read("/live/scenes", 60000).wait() catch {
            _ => ""
          }
        }),
      )
    }
    Catalogued(body) => {
      let scenes = @wire.scenes_of(@wire.parsed(body))
      // None came: the next search asks again.
      let scenes = if scenes.is_empty() { None } else { Some(scenes) }
      (with_live({ ..l, scenes, }), @cmd.none)
    }
    Of(id, m) =>
      if id == l.id {
        live_update(s, m, send)
      } else {
        (s, @cmd.none)
      }
    App(id, scene) => {
      guard l.apps.iter().find_first(a => a.id == id) is Some(app) else {
        return (s, @cmd.none)
      }
      on(l.go(app, scene, send))
    }
    Platform(device) => {
      let l = { ..l, device, }
      guard picked(l) is Some(app) else {
        return (with_live({ ..l, platform: device, }), @cmd.none)
      }
      on(l.go(app, l.scene(), send))
    }
    Scene(id) =>
      match nearest(l.variants, id, l.wish) {
        Some(at) if at != l.at => on({ ..l, viewing: 0, }.pick(at, send))
        Some(_) => (with_live({ ..l, viewing: 0, }), @cmd.none)
        _ => (s, @cmd.none)
      }
    // The rest of the wish follows the variant shown, where the owner said
    // nothing of it: dark in German stays German.
    Facet(i, value) => {
      guard l.variants.get(l.at) is Some(now) else { return (s, @cmd.none) }
      let now_is = facets(now.variant)
      let wish = l.wish.mapi((j, w) => {
        if j == i {
          value
        } else if w == "" {
          now_is[j]
        } else {
          w
        }
      })
      match nearest(l.variants, now.scenario, wish, first=i) {
        Some(at) => on({ ..l, wish, viewing: 0, }.pick(at, send))
        None => (s, @cmd.none)
      }
    }
    Poll => {
      let l = { ..l, beat: l.beat + 1, ticks: 0, }
      live_update(with_live(l), Beat(l.beat), send)
    }
    // While the page shows, the state is read twice a second, a new frame
    // fetched only when the state names one, and the apps every two
    // seconds, as providers start and stop.
    Beat(beat) =>
      if s.page != Live || beat != l.beat {
        (s, @cmd.none)
      } else {
        let next = @cmd.delay(send(Lived(Beat(beat))), 500)
        let reads = []
        if l.id != "" {
          reads.push(call(l, "state", "", t => Stated(t), send))
        }
        // At once where there is no session to show.
        if l.ticks % 4 == (if l.id == "" { 0 } else { 3 }) {
          reads.push(discovery(send))
        }
        (with_live({ ..l, ticks: l.ticks + 1, }), @cmd.batch([..reads, next]))
      }
    Stated(body) => {
      let stated = @wire.answer_of(body)
      // The server has the session no more, as after it was swapped for
      // another version, or its provider has gone: what it showed stays, to
      // go on from, at once if the owner is still signed in once its app
      // runs (ADR 0017).
      if stated.ended {
        let next = {
          ..l,
          id: "",
          token: "",
          controls: [],
          status: stated.error,
          busy: false,
          queued: false,
          down: None,
          wheel: None,
          pressed: "",
          target: "",
          drawing: None,
          asked: false,
          entered: false,
        }
        return on(next.pruned(send))
      }
      guard stated.state is Some(state) else {
        return (with_live({ ..l, status: stated.error, }), @cmd.none)
      }
      // The scene gone on at is gone from the app: said in the owner's words,
      // by its title, never in the provider's.
      let lost = match l.back {
        Some(v) if stated.lost != "" && state.scenario != v.scenario =>
          "\{l.app_name} 已经没有「\{v.title}」这个场景，先显示第一个"
        _ => stated.lost
      }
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
        app_name: if stated.app.name == "" {
          l.app_name
        } else {
          stated.app.name
        },
        platform: @review.target_key(stated.target),
        runtime: stated.runtime,
        annotation: stated.annotation,
      }
      let fetches = []
      if state.frame != l.shown {
        fetches.push(picture(l, send))
      }
      // The controls of another generation are stale.
      if lost != "" || state.generation != l.state.generation {
        fetches.push(call(l, "inspect", "", t => Inspected(t), send))
      }
      let (next, went) = { ..next, shown: state.frame, }.settle(send)
      (with_live(next), @cmd.batch([..fetches, went]))
    }
    // A picture a marked frame still shows outlives the app's next one.
    Framed(pictured, url, same) => {
      let pressed = if l.quiet && same { unmoved(l.pressed) } else { l.pressed }
      let next = { ..l, picture: url, pictured, pressed, quiet: false, }
      let old = l.picture
      let kept = l.marked.iter().any(f => f.picture == old)
      let cmd = if kept { @cmd.none } else { then(() => revoke(old)) }
      (with_live(next), cmd)
    }
    Inspected(body) =>
      (
        with_live({ ..l, controls: @wire.controls_of(@wire.parsed(body)), }),
        @cmd.none,
      )
    Listed(body) => {
      let l = { ..l, variants: @wire.variants_of(@wire.parsed(body)), }
      if l.link is Some(_) {
        return on({ ..l, at: scene_at(l, l.state), }.settle(send))
      }
      // Gone on from an ended one, it starts where the server was asked to.
      guard l.want != "" || (l.back is None && l.wish.iter().any(w => w != "")) else {
        return (with_live({ ..l, at: scene_at(l, l.state), }), @cmd.none)
      }
      let has = l.variants.iter().any(v => v.scenario == l.want)
      let first = l.variants.get(0).map(v => v.scenario).unwrap_or("")
      let status = if l.want != "" && !has {
        "\{l.app_name} 在这个平台上没有这个场景，先显示它的第一个"
      } else {
        l.status
      }
      let scene = if has { l.want } else { first }
      let l = { ..l, want: "", }
      match nearest(l.variants, scene, l.wish) {
        Some(at) => on(l.pick(at, send, status~))
        None => (with_live(l), @cmd.none)
      }
    }
    Renew(verb) => {
      guard !l.busy && l.id != "" else { return (s, @cmd.none) }
      (
        with_live({ ..l, busy: true, viewing: 0, target: "", pressed: "", }),
        call(l, verb, "{}", t => Done(verb, t), send),
      )
    }
    Done(verb, body) => {
      let status = match (verb, @wire.answer_of(body).error) {
        (_, why) if why != "" => "未执行：" + why
        ("reload", _) => "已按新代码重载，保留了输入"
        ("reset", _) => "已重置，场景回到起点"
        // What was said of the scene chosen stays.
        _ => l.status
      }
      // A switch chosen meanwhile starts the scene again.
      if l.queued {
        return on(l.unqueued(refresh(l), send))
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
    Operate(operating) =>
      (
        with_live({
          ..l,
          operating,
          viewing: if operating {
            0
          } else {
            l.viewing
          },
          drawing: None,
          down: None,
          wheel: None,
          pressed: "",
          target: "",
        }),
        @cmd.none,
      )
    Press(x, y) =>
      if l.operating {
        (with_live({ ..l, down: Some((clamp(x), clamp(y))), }), @cmd.none)
      } else {
        on(l.draw(clamp(x), clamp(y), send))
      }
    Drag(x, y) =>
      match l.drawing {
        Some(d) => {
          let drawing = { ..d, width: clamp(x) - d.x, height: clamp(y) - d.y, }
          (with_live({ ..l, drawing: Some(drawing), }), @cmd.none)
        }
        None => (s, @cmd.none)
      }
    Release(x, y) => {
      let (x, y) = (clamp(x), clamp(y))
      if l.down is Some((from_x, from_y)) {
        let next = { ..l, down: None, }
        if l.busy {
          return (
            with_live({
              ..next,
              pressed: "上一步还没完成，再点一次",
            }),
            @cmd.none,
          )
        }
        let (w, h) = (l.state.width, l.state.height)
        let (dx, dy) = ((from_x - x) * w, (from_y - y) * h)
        // A finger has no wheel: a drag scrolls what it started on.
        if dx.abs() >= 6.0 || dy.abs() >= 6.0 {
          let turn = Turn({ x: from_x, y: from_y, dx, dy, })
          return live_update(with_live(next), turn, send)
        }
        return act(next, { "kind": "click", "x": x * w, "y": y * h })
      }
      guard l.drawing is Some(d) else { return (s, @cmd.none) }
      guard l.shows() is Some(frame) else { return (s, @cmd.none) }
      let note = { ..shaped(d, x, y, frame.state), token: uuid(), }
      let next = { ..l, drawing: None, notes: [..l.notes, note], }
      (
        with_live({ ..next, context: "", copied: false, }),
        then(() => reveal(".marked-notes li:last-child textarea")),
      )
    }
    Abandon => on({ ..l, drawing: None, down: None, }.pruned(send))
    // What the wheel turns while the app is busy is sent together after.
    Turn(wheel) => {
      guard l.operating && l.id != "" else { return (s, @cmd.none) }
      let wheel = match l.wheel {
        Some(w) => { ..wheel, dx: wheel.dx + w.dx, dy: wheel.dy + w.dy, }
        None => wheel
      }
      let (dx, dy) = (wheel.dx.round(), wheel.dy.round())
      if l.busy || (dx == 0.0 && dy == 0.0) {
        return (with_live({ ..l, wheel: Some(wheel), }), @cmd.none)
      }
      act({ ..l, wheel: None, }, {
        "kind": "scroll",
        "x": wheel.x * l.state.width,
        "y": wheel.y * l.state.height,
        "dx": dx,
        "dy": dy,
      })
    }
    Acted(body) => {
      let did = @wire.acted_of(body)
      let control = l.controls
        .iter()
        .find_first(c => c.semantic == did.semantic)
      let label = match control {
        Some(c) if c.label != "" => c.label
        _ => did.semantic
      }
      let still = !did.changed
      let field = control is Some(c) && c.has("textField")
      let pressed = match (did.reason, did.kind) {
        ("missing-target", _) => "这里没有能点的东西"
        ("not-scrollable", _) => "这里没有能滚动的内容"
        _ if did.error != "" => "没成：" + did.error
        (_, "scroll") if still => "「\{label}」滚不动了"
        (_, "scroll") => "滚动了「\{label}」"
        (_, "type") => "输入到了「\{label}」"
        _ => "刚点了「\{label}」"
      }
      let failed = did.error != ""
      let click = did.kind == "click"
      let l = {
        ..l,
        busy: false,
        pressed,
        target: if click && field {
          did.semantic
        } else {
          l.target
        },
      }
      // A press that names no change did nothing unless the picture after it
      // differs: what is drawn alone is no control's.
      let quiet = click && still && !field && !failed
      let moved = !failed && did.frame != l.pictured
      let l = if quiet && !moved {
        { ..l, pressed: unmoved(pressed), }
      } else {
        { ..l, quiet, }
      }
      let l = if moved { { ..l, shown: did.frame, } } else { l }
      let cmds = [
        call(l, "inspect", "", t => Inspected(t), send),
        if moved {
          picture(l, send)
        } else {
          @cmd.none
        },
        if click && field {
          then(() => reveal(".type input"))
        } else {
          @cmd.none
        },
      ]
      // A scene chosen meanwhile, else the wheel turned meanwhile.
      if l.queued {
        return on(l.unqueued(@cmd.batch(cmds), send))
      }
      let (next, turned) = match l.wheel {
        Some(w) => live_update(with_live({ ..l, wheel: None, }), Turn(w), send)
        None => (with_live(l), @cmd.none)
      }
      (next, @cmd.batch([..cmds, turned]))
    }
    Type(text) => (with_live({ ..l, text, }), @cmd.none)
    Typed => {
      guard l.target != "" && l.text != "" else { return (s, @cmd.none) }
      act({ ..l, text: "", }, {
        "kind": "type",
        "semanticId": l.target,
        "text": l.text,
      })
    }
    Export =>
      (
        s,
        @cmd.perform(_ => send(Lived(Of(l.id, Done("export", "")))), () => {
          save_recording(l.id, l.token).wait() catch {
            _ => ""
          }
        }),
      )
    Link => {
      guard l.place() is Some(place) else { return (s, @cmd.none) }
      let link = address_at(place.fragment())
      (
        s,
        @cmd.perform(ok => send(Lived(Linked(ok))), () => {
          copy(link).wait() catch {
            _ => false
          }
        }),
      )
    }
    Linked(ok) => {
      let status = if ok {
        "链接已复制，打开就是这个画面"
      } else {
        "剪贴板不可用：地址栏里就是这个画面的链接"
      }
      (with_live({ ..l, status, }), @cmd.none)
    }
    Holding(id, body) => (with_live(l.holding(id, body)), @cmd.none)
    Write(i, text) => {
      let notes = l.notes.mapi((j, n) => {
        if i == j {
          { ..n, text, why: "", }
        } else {
          n
        }
      })
      (with_live({ ..l, notes, }), @cmd.none)
    }
    Drop(i) => {
      let notes = l.notes.copy()
      if i >= 0 && i < notes.length() {
        notes.remove(i) |> ignore
      }
      on({ ..l, notes, }.pruned(send))
    }
    Discard => on({ ..l, notes: [], drawing: None, }.pruned(send))
    Return(i) => on(l.back_to(i, send))
    Resume => (with_live({ ..l, viewing: 0, }), @cmd.none)
    SaveNotes => on(l.save_notes(send))
    NotesSaved(tokens, body) => {
      let (next, cmd) = l.notes_saved(tokens, body).pruned(send)
      let read = if next.sending == 0 {
        fetch_library(send, query=wanted(s))
      } else {
        @cmd.none
      }
      (with_live(next), @cmd.batch([cmd, read]))
    }
    Hand => on(l.hand(send))
    Handed(id, body) => {
      let next = l.handed(id, body)
      guard next.sending == 0 else { return (with_live(next), @cmd.none) }
      let whole = next.context
      let copying = if whole == "" {
        @cmd.none
      } else {
        @cmd.perform(ok => send(Lived(Pasted(ok))), () => {
          copy(whole).wait() catch {
            _ => false
          }
        })
      }
      (
        with_live(next),
        @cmd.batch([copying, fetch_library(send, query=wanted(s))]),
      )
    }
    Pasted(copied) => (with_live({ ..l, copied, }), @cmd.none)
  }
}

///|
/// What is said of a press that changed nothing, `pressed` what it hit.
fn unmoved(pressed : String) -> String {
  pressed + "，但 App 没反应"
}

///|
/// The id of the scene shown, "" before the session lists any.
fn Live::scene(l : Live) -> String {
  l.variants.get(l.at).map(v => v.scenario).unwrap_or(l.state.scenario)
}

///|
/// A fraction of the frame, kept on it: a pointer can leave the frame while
/// it draws.
fn clamp(f : Double) -> Double {
  Double::min(1.0, Double::max(0.0, f))
}

///|
/// Puts the field `css` names in sight of its own column, never moving the
/// page, and the cursor in it when it takes one.
extern "js" fn reveal(css : String) -> Unit =
  #| css => {
  #|   const e = document.querySelector(css), column = e?.closest('.column')
  #|   if (!e) return
  #|   if (column) {
  #|     const [a, b] = [e.getBoundingClientRect(), column.getBoundingClientRect()]
  #|     if (a.top < b.top) column.scrollTop -= b.top - a.top + 12
  #|     else if (a.bottom > b.bottom) column.scrollTop += a.bottom - b.bottom + 12
  #|   }
  #|   if (e.matches('input,textarea')) e.focus({preventScroll: true})
  #| }

///|
/// The app a session opens on: the only one there is, else the one chosen
/// last, here or before, or by a link, none while it does not run.
fn picked(l : Live) -> @wire.App? {
  match l.apps {
    [one] if !l.ended() && l.link is None => Some(one)
    apps => apps.iter().find_first(a => a.id == l.app)
  }
}

///|
/// The platform to open `app` on: `device` where the app has it, else the
/// first it has, "" for an app whose providers name no target.
fn settled(app : @wire.App, device : String) -> String {
  let available = app.targets.filter(t => t.available)
  if available.iter().any(t => t.key == device) {
    device
  } else {
    available.get(0).map(t => t.key).unwrap_or("")
  }
}

///|
/// The body of the request that opens a session: the chosen app, and the
/// chosen platform's target, which carries the opt-in where it needs it (ADR
/// 0008); none for none. After an ended session, the scene it showed, to
/// start at (ADR 0017).
fn start_body(l : Live) -> Json {
  let body : Map[String, Json] = Map([])
  if picked(l) is Some(app) {
    body["app"] = Json::string(app.id)
    if l.platform != "" {
      let row = app.targets.iter().find_first(t => t.key == l.platform)
      body["target"] = match row {
        Some({ target, .. }) if target is Object(_) => target
        _ => @review.target_of_key(l.platform)
      }
    }
    if l.ended() {
      body["scenario"] = Json::string(l.state.scenario)
      body["variant"] = l.state.variant
    }
  }
  Json::object(body)
}

///|
/// What a variant is, facet by facet: its appearance, language, text size,
/// size, and, where those tell two apart no more, its id.
fn facets(variant : Json) -> Array[String] {
  let of = (key : String) => {
    match variant {
      Object(v) =>
        match v.get(key) {
          Some(String(s)) => s
          Some(Number(n, ..)) => n.to_int().to_string()
          _ => ""
        }
      _ => ""
    }
  }
  [
    of("appearance"),
    of("locale"),
    of("textCategory"),
    "\{of("width")}×\{of("height")}",
    of("id"),
  ]
}

///|
/// The row of `scenario` nearest to `wish`: the one that keeps the facet
/// `first`, then as many as it can, the earlier ones before the later.
fn nearest(
  variants : Array[@wire.Variant],
  scenario : String,
  wish : Array[String],
  first~ : Int32 = -1,
) -> Int32? {
  let mut best : (Int32, Int32)? = None
  for at, v in variants {
    guard v.scenario == scenario else { continue }
    let mut score = 0
    for i, value in facets(v.variant) {
      if wish[i] != "" && value == wish[i] {
        score += if i == first { 100 } else { 1 << (4 - i) }
      }
    }
    if best is None || (best is Some((_, most)) && score > most) {
      best = Some((at, score))
    }
  }
  best.map(b => b.0)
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
    return send(Lived(Of(l.id, Done("select", "{}"))))
  }
  let body : Json = { "scenario": v.scenario, "variant": v.variant }
  call(l, "select", body.stringify(), t => Done("select", t), send)
}
