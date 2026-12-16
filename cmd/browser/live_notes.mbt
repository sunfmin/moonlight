///|
/// A frame of the app the owner marked, as it was then: its picture in this
/// tab, and `held`, the id the server holds it by until its notes are sent
/// (ADR 0018), "" while it answers or for `why` it could not.
#derive(Eq)
priv struct Marked {
  id : Int32
  held : String
  why : String
  picture : String
  state : @wire.State
  app : String
  app_name : String
  platform : String
  /// The title of its scene.
  title : String
}

///|
/// One note on the marked frame `frame`: a point, or a box from it when
/// `width` and `height` are not 0, in fractions of the frame from its top
/// left; and why it was not sent, "" for none.
#derive(Eq)
priv struct LiveNote {
  frame : Int32
  x : Double
  y : Double
  width : Double
  height : Double
  text : String
  token : String
  why : String
}

///|
/// One call on a held frame: the answer's JSON, or `{"error": …}`.
extern "js" fn held_call(
  held : String,
  path : String,
  body : String,
) -> @js.Promise[String] =
  #| (held, path, body) => fetch('/held/' + held + '/' + path, {method: 'POST', body, headers: {'Content-Type': 'application/json', 'X-Moonlight': 'live'}})
  #|   .then(async r => r.status === 404 ? JSON.stringify({error: '这一帧已不在 Moonlight 里，请在新画面上重新标注'}) : (await r.text()) || JSON.stringify({error: '请求被拒绝'}))
  #|   .catch(() => JSON.stringify({error: '连接中断，请再试一次'}))

///|
/// Runs `held_call`, and what it answered.
fn on_held(
  f : Marked,
  path : String,
  body : Json,
  answer : (String) -> LiveMsg,
  send : @cmd.Emit[Msg],
) -> @cmd.Cmd {
  @cmd.perform(t => send(Lived(answer(t))), () => {
    held_call(f.held, path, body.stringify()).wait() catch {
      _ => ""
    }
  })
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
/// The marked frame shown, none while the app's own is.
fn Live::shows(l : Live) -> Marked? {
  l.marked.iter().find_first(f => f.id == l.viewing)
}

///|
/// Starts a note at a point of the frame shown. The first on the app's frame
/// marks it: it stays shown, and the server holds it as it is now. None
/// starts while the app is busy, or where it cannot be annotated.
fn Live::draw(
  l : Live,
  x : Double,
  y : Double,
  send : @cmd.Emit[Msg],
) -> (Live, @cmd.Cmd) {
  let note = frame => {
    Some({ frame, x, y, width: 0, height: 0, text: "", token: "", why: "", })
  }
  guard l.drawing is None else { return (l, @cmd.none) }
  if l.shows() is Some(f) {
    guard f.why == "" else { return (l, @cmd.none) }
    return ({ ..l, drawing: note(f.id), }, @cmd.none)
  }
  guard l.annotation == "" && l.picture != "" && !l.busy && l.id != "" else {
    return (l, @cmd.none)
  }
  let id = l.next
  let frame = {
    id,
    held: "",
    why: "",
    picture: l.picture,
    state: l.state,
    app: l.app,
    app_name: l.app_name,
    platform: l.platform,
    title: l.title(),
  }
  let body : Json = { "frame": l.pictured }
  (
    {
      ..l,
      next: id + 1,
      marked: [..l.marked, frame],
      viewing: id,
      drawing: note(id),
    },
    @cmd.perform(t => send(Lived(Holding(id, t))), () => {
      live_call(l.id, l.token, "hold", body.stringify()).wait() catch {
        _ => ""
      }
    }),
  )
}

///|
/// The title of the scene shown.
fn Live::title(l : Live) -> String {
  match l.variants.get(l.at) {
    Some(v) if v.title != "" => v.title
    _ => l.scene()
  }
}

///|
/// The marked frame `id` with what holding it answered.
fn Live::holding(l : Live, id : Int32, body : String) -> Live {
  let (held, why) = match @wire.parsed(body) {
    Object({ "held": String(held), .. }) => (held, "")
    _ => ("", refusal(body))
  }
  let marked = l.marked.map(f => {
    if f.id == id {
      { ..f, held, why, }
    } else {
      f
    }
  })
  { ..l, marked, }
}

///|
/// Why `body` did not do what was asked.
fn refusal(body : String) -> String {
  match @wire.answer_of(body).error {
    "" => "请求被拒绝"
    why => why
  }
}

///|
/// `l` without the marked frames no note is on any more, let go here and by
/// the server; with the last of them what was copied goes too.
fn Live::pruned(l : Live, send : @cmd.Emit[Msg]) -> (Live, @cmd.Cmd) {
  let (marked, gone) = ([], [])
  for f in l.marked {
    if l.notes.iter().any(n => n.frame == f.id) ||
      (l.drawing is Some(d) && d.frame == f.id) {
      marked.push(f)
    } else {
      gone.push(f)
    }
  }
  let viewing = if marked.iter().any(f => f.id == l.viewing) {
    l.viewing
  } else {
    0
  }
  let cmds = gone.map(f => {
    let shared = f.picture == l.picture ||
      marked.iter().any(m => m.picture == f.picture)
    @cmd.batch([
      if shared {
        @cmd.none
      } else {
        then(() => revoke(f.picture))
      },
      if f.held == "" {
        @cmd.none
      } else {
        on_held(f, "release", {}, _ => Pasted(false), send)
      },
    ])
  })
  let next = { ..l, marked, viewing, }
  let next = if marked.is_empty() {
    { ..next, context: "", discussions: [], copied: false, }
  } else {
    next
  }
  (next, @cmd.batch(cmds))
}

///|
/// Shows the frame the note at `i` was made on, the app's session taken to
/// its scene behind it where that app still runs, and takes notes again.
fn Live::back_to(
  l : Live,
  i : Int32,
  send : @cmd.Emit[Msg],
) -> (Live, @cmd.Cmd) {
  guard l.notes.get(i) is Some(note) &&
    l.marked.iter().find_first(f => f.id == note.frame) is Some(f) else {
    return (l, @cmd.none)
  }
  let l = {
    ..l,
    operating: false,
    down: None,
    wheel: None,
    pressed: "",
    target: "",
  }
  guard l.apps.iter().find_first(a => a.id == f.app) is Some(app) else {
    return ({ ..l, viewing: f.id, }, @cmd.none)
  }
  let there = {
    ..l,
    device: if f.platform == "" {
      l.device
    } else {
      f.platform
    },
    wish: facets(f.state.variant),
  }
  let (next, cmd) = there.go(app, f.state.scenario, send)
  ({ ..next, viewing: f.id, }, cmd)
}

///|
/// Whether the notes can be handed over: there are some on a frame the
/// server holds, and nothing is under way. Their words are optional.
fn Live::selected(l : Live) -> Bool {
  l.sending == 0 &&
  l.drawing is None &&
  l.marked.iter().all(f => f.held != "" || f.why != "") &&
  l.marked.iter().any(f => f.held != "")
}

///|
/// Whether any note can be sent: it has words, and its frame is held.
fn Live::ready(l : Live) -> Bool {
  l.selected() &&
  l.marked.iter().any(f => f.held != "" && !l.worded(f).is_empty())
}

///|
/// The notes on `f` that can be filed: those with words.
fn Live::worded(l : Live, f : Marked) -> Array[LiveNote] {
  l.notes.filter(n => n.frame == f.id && @review.valid_note(n.text))
}

///|
/// A note as the routes take it: its place, words and token.
fn LiveNote::json(n : LiveNote) -> Json {
  {
    "x": n.x,
    "y": n.y,
    "width": n.width,
    "height": n.height,
    "text": n.text.trim().to_owned(),
    "token": n.token,
  }
}

///|
/// Files each marked frame's notes under its own app's project, all at once;
/// a note without words stays and says so.
fn Live::deliver(l : Live, send : @cmd.Emit[Msg]) -> (Live, @cmd.Cmd) {
  guard l.ready() else { return (l, @cmd.none) }
  let cmds = []
  for f in l.marked {
    let notes = l.worded(f)
    guard f.held != "" && !notes.is_empty() else { continue }
    let body : Json = { "notes": Json::array(notes.map(n => n.json())) }
    let tokens = notes.map(n => n.token)
    cmds.push(on_held(f, "annotate", body, t => Delivered(tokens, t), send))
  }
  let notes = l.notes.map(n => {
    let why = if @review.valid_note(n.text) {
      ""
    } else {
      "没有发：还没写意见"
    }
    { ..n, why, }
  })
  let sending = cmds.length()
  (
    {
      ..l,
      notes,
      sending,
      sent: [],
      destinations: [],
      context: "",
      copied: false,
    },
    @cmd.batch(cmds),
  )
}

///|
/// What filing the notes `tokens` of one marked frame answered: filed,
/// they go; refused, they stay with why.
fn Live::delivered(l : Live, tokens : Array[String], body : String) -> Live {
  let l = { ..l, sending: l.sending - 1, }
  guard @wire.parsed(body) is Object(o) &&
    o.get("annotations") is Some(Array(rows)) else {
    let why = "没有发：" + refusal(body)
    let notes = l.notes.map(n => {
      if tokens.contains(n.token) {
        { ..n, why, }
      } else {
        n
      }
    })
    return { ..l, notes, }
  }
  let ids = rows.filter_map(id => {
    guard id is Number(n, ..) else { None }
    Some(n.to_int())
  })
  let field = (key : String) => {
    match o.get(key) {
      Some(String(v)) => v
      _ => ""
    }
  }
  let where_ = if field("checkout") == "" {
    "\{field("project")} 未绑定，绑定后投递"
  } else {
    "\{field("project")} 投递到 Factorium · \{field("checkout")}"
  }
  {
    ..l,
    notes: l.notes.filter(n => !tokens.contains(n.token)),
    sent: [..l.sent, ..ids],
    destinations: if l.destinations.contains(where_) {
      l.destinations
    } else {
      [..l.destinations, where_]
    },
  }
}

///|
/// Asks the context of each marked frame's notes; they stay, for «发反馈» on
/// the same capture.
fn Live::hand(l : Live, send : @cmd.Emit[Msg]) -> (Live, @cmd.Cmd) {
  guard l.selected() else { return (l, @cmd.none) }
  let held = l.marked.filter(f => f.held != "")
  let cmds = held.map(f => {
    let marks = l.notes.filter(n => n.frame == f.id).map(n => n.json())
    let body : Json = { "marks": Json::array(marks) }
    on_held(f, "context", body, t => Handed(f.id, t), send)
  })
  (
    {
      ..l,
      sending: held.length(),
      notes: l.notes.map(n => { ..n, why: "", }),
      parts: [],
      context: "",
      discussions: [],
      copied: false,
    },
    @cmd.batch(cmds),
  )
}

///|
/// What asking the context of the marked frame `id` answered; with the last
/// answer, `context` is the whole.
fn Live::handed(l : Live, id : Int32, body : String) -> Live {
  let l = { ..l, sending: l.sending - 1, }
  let l = match @wire.parsed(body) {
    Object({ "markdown": String(part), "discussion": Number(d, ..), .. }) =>
      {
        ..l,
        parts: [..l.parts, (id, part)],
        discussions: [..l.discussions, d.to_int()],
      }
    _ => {
      let why = "没有复制：" + refusal(body)
      let notes = l.notes.map(n => if n.frame == id { { ..n, why, } } else { n })
      { ..l, notes, }
    }
  }
  if l.sending == 0 {
    { ..l, context: l.whole(), }
  } else {
    l
  }
}

///|
/// The contexts of `l.parts` as one, in the order the frames were marked.
/// Each numbers its own notes from 1, as its picture does: where there are
/// several frames, each says which of the page's numbers those are.
fn Live::whole(l : Live) -> String {
  let parts = l.marked.filter_map(f => {
    l.parts.iter().find_first(p => p.0 == f.id).map(p => (f, p.1))
  })
  if parts is [] {
    return ""
  }
  if l.marked is [_] {
    return parts[0].1
  }
  let n = parts.length()
  let heads = parts.mapi((i, part) => {
    let (f, text) = part
    let numbers = []
    for j, note in l.notes {
      if note.frame == f.id {
        numbers.push((j + 1).to_string())
      }
    }
    "<!-- frame \{i + 1} of \{n} -->\n\nFrame \{i + 1} of \{n}: \{f.app_name}, \{f.title}. Its selections, numbered from 1 below, are the owner's \{numbers.join(", ")}.\n\n\{text}"
  })
  "The owner marked \{n} frames in Moonlight and hands them to you together. Each has its own context below, with its own picture and discussion.\n\n" +
  heads.join("\n")
}
