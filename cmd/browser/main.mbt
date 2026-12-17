///|
#derive(Eq)
priv enum Page {
  Today
  Projects
  Stars
  Feedback
  Wall(String)
  Live
  /// 待签名: the owner's decisions waiting for the passkey.
  Signing
}

///|
#derive(Eq)
priv struct Model {
  /// The versions the studio holds: the overview's, and every version of
  /// the project it opened (ADR 0011).
  versions : Array[@review.Version]
  /// The projects, each with its cover, as the overview lists them.
  projects : Array[@review.Listing]
  /// The overview's versions: each cover, and each across projects that a
  /// list shows (a favourite, one with a note or a discussion).
  listed : Array[@review.Version]
  /// The project opened, as its read asked for it (`wanted`), "" for none,
  /// and its versions.
  opened : String
  project : Array[@review.Version]
  /// The project read in flight, as `wanted` asked for it, so a second
  /// navigation before it answers does not ask again.
  asking : String
  page : Page
  origin : Page
  focus : Int32?
  theme : Int32
  compare : Bool
  /// The version compared beside the one shown, or 0 for its previous
  /// revision.
  against : Int32
  zoom : Bool
  error : String
  draft : Draft?
  saving : Bool
  loading : Bool
  filter : String
  selected : Int32
  details : Int32
  waiting : Array[Int32]
  toast : Int32
  minute : Int32
  owner : @review.Owner?
  /// The owner's public key was just copied.
  copied : Bool
  flows : Array[@review.Flow]
  /// The owner's decisions waiting for the passkey, as the server read them.
  pending : Array[Waiting]
  /// What the last press did: what it signed, or why not, and what it left
  /// out as stale; "" before one.
  pressed : String
  /// An owner's ceremony is in progress: one at a time.
  signing : Bool
  live : Live
  /// The notes 反馈 shows alone, as a live filing links to them; none for
  /// every note.
  only : Array[Int32]
  /// The discussion the studio's panel shows, 0 for none (ADR 0010).
  discussion : Int32
  /// The originals being fetched, and those that arrived, by digest
  /// (ADR 0014).
  fetching : Array[String]
  arrived : Array[String]
}

///|
priv enum Msg {
  Mark(Double, Double)
  Cancel
  Text(String)
  Save(@review.Edit)
  Saved(Int32, Draft?)
  Filter(String)
  Locate(Int32, Int32)
  /// Opens a version with one of its discussions shown.
  Discussed(Int32, Int32)
  /// Opens a version after a change beside the one before it.
  Contrast(Int32, Int32)
  Details(Int32)
  Dismiss(Int32)
  Tick
  Refresh
  Loaded(String)
  /// The versions of the project the read `wanted` asked for.
  Opened(String, String)
  Follow
  Navigate(Page)
  Back
  Open(Int32)
  Mode
  Compare
  /// Compare beside this version: another revision or another host's.
  Against(Int32)
  Zoom
  Judged(String)
  Charted(String)
  /// The pending decisions, as `GET /pending` answered them.
  Waited(String)
  /// The owner's decision on a subject, kept pending.
  Decide(String, String)
  /// A pending decision taken out.
  Unpend(Int32)
  /// The one press that signs the pending decisions listed.
  Seal
  /// The press's outcome: what it signed and left out, or why not.
  Sealed(String)
  Decided(String)
  Copy(String)
  Copied(Bool)
  Lived(LiveMsg)
  /// The previous or the next of the studio's rows, by ← and →, or of the
  /// live app's scenes, by ↑ and ↓.
  Step(Int32)
  /// The original of this digest was fetched, or cannot be.
  Arrived(String)
}

///|
extern "js" fn request(path : String) -> @js.Promise[String] =
  #| path => window.moonRead = (window.moonRead || Promise.resolve()).catch(()=>{}).then(() =>
  #|   fetch(path,{signal:AbortSignal.timeout(8000)}).then(r=>r.ok||r.status===503?r.text():''))

///|
extern "js" fn encode(text : String) -> String =
  #| text => encodeURIComponent(text)

///|
/// The project whose versions the page needs, as `/library` takes it:
/// `project=<name>` for the one shown, `version=<id>` for a version not yet
/// read, "" for none.
fn wanted(s : Model) -> String {
  match s.focus {
    Some(id) =>
      match s.versions.search_by(v => v.id == id) {
        Some(i) => "project=" + encode(s.versions[i].project)
        None => "version=" + id.to_string()
      }
    None =>
      match s.page {
        Wall(name) => "project=" + encode(name)
        _ => ""
      }
  }
}

///|
/// The versions of the project `query` names (`wanted`), as `/library`
/// answers them; "" for none, or no answer.
async fn project_read(query : String) -> String noraise {
  guard query != "" else { return "" }
  request("/library?" + query).wait() catch {
    _ => ""
  }
}

///|
/// Reads the versions of the project `query` names (`wanted`).
fn fetch_project(send : @cmd.Emit[Msg], query : String) -> @cmd.Cmd {
  @cmd.perform(body => send(Opened(query, body)), () => project_read(query))
}

///|
/// `older` and `newer` as one list, a version in both as `newer` read it,
/// in the library's order: by submission, latest first, then as submitted.
fn merged(
  older : Array[@review.Version],
  newer : Array[@review.Version],
) -> Array[@review.Version] {
  let by_id : Map[Int32, @review.Version] = Map([])
  for v in [..older, ..newer] {
    by_id[v.id] = v
  }
  let all = by_id.values().to_array()
  all.sort_by((a, b) => {
    if a.submission != b.submission {
      b.submission.compare(a.submission)
    } else {
      a.id.compare(b.id)
    }
  })
  all
}

///|
extern "js" fn today(iso : String) -> Bool =
  #| iso => new Date(iso).toDateString() === new Date().toDateString()

///|
extern "js" fn date() -> String =
  #| () => new Date().toLocaleDateString("zh-CN",{year:"numeric",month:"long",day:"numeric"})

///|
extern "js" fn stamp(iso : String) -> String =
  #| iso => new Date(iso).toLocaleString("zh-CN",{month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hour12:false})

///|
/// Reads the library's overview, the versions of the project `query`
/// names (`wanted`), the owner and the flows, all at once, and then runs
/// `after`.
fn fetch_library(
  send : @cmd.Emit[Msg],
  query~ : String,
  after~ : @cmd.Cmd = @cmd.none,
) -> @cmd.Cmd {
  @cmd.perform(cmd => cmd, () => {
    let library = request("/library")
    let owner = read("/owner")
    let flows = read("/flows")
    let pending = read("/pending")
    let library = library.wait() catch { _ => "" }
    let project = project_read(query)
    let owner = owner.wait() catch { _ => "" }
    let flows = flows.wait() catch { _ => "" }
    let pending = pending.wait() catch { _ => "" }
    @cmd.batch([
      send(Loaded(library)),
      send(Opened(query, project)),
      send(Judged(owner)),
      send(Charted(flows)),
      send(Waited(pending)),
      after,
    ])
  })
}

///|
/// What the toast says when the library did not load from `body`: the
/// server's refusal, its message and fix, when it answered one (a server
/// older than its store names the restart), else that the local service
/// did not answer.
fn unread(body : String) -> String {
  let answer = @json.parse(body) catch { _ => Json::null() }
  guard answer is Object(o) &&
    o.get("faults") is Some(Array(faults)) &&
    faults.get(0) is Some(Object(fault)) &&
    fault.get("message") is Some(String(message)) &&
    fault.get("fix") is Some(String(fix)) else {
    return "读取失败，请检查本地服务"
  }
  "读取失败：\{message}。\{fix}"
}

///|
fn update(s : Model, m : Msg, send : @cmd.Emit[Msg]) -> (Model, @cmd.Cmd) {
  let go = next => navigate(s, next, m, send)
  let next = match m {
    // The next poll waits for this one's answers: on a slow host (a
    // read 1 to 8 s) a poll on a fixed beat piled reads up on the
    // server until each outlived its timeout, and the page stopped seeing
    // the store.
    Tick =>
      return (
        s,
        fetch_library(send, query=wanted(s), after=@cmd.delay(send(Tick), 1200)),
      )
    Details(id) =>
      return (
        { ..s, details: id, },
        @cmd.custom_cmd(_ => dialog(id), kind=AfterRender),
      )
    Dismiss(id) =>
      if id == s.toast {
        return notify({ ..s, toast: 0, }, send)
      } else {
        s
      }
    Refresh => return (s, fetch_library(send, query=wanted(s)))
    Judged(body) => {
      let json = @json.parse(body) catch { _ => return (s, @cmd.none) }
      { ..s, owner: @review.owner_of(json), }
    }
    Charted(body) => {
      let flows : Array[@review.Flow] = try {
        guard @json.parse(body) is Object(o) && o.get("flows") is Some(rows) else {
          fail("no flows")
        }
        @json.from_json(rows)
      } catch {
        _ => return (s, @cmd.none)
      }
      { ..s, flows, }
    }
    Waited(body) =>
      match waiting_of(body) {
        Some(pending) => { ..s, pending, }
        None => return (s, @cmd.none)
      }
    Decide(subject, decision) => {
      if s.signing {
        return (s, @cmd.none)
      }
      return (
        { ..s, signing: true, error: "", },
        pending_post("/pending", proposal(subject, decision), send),
      )
    }
    Unpend(id) => {
      if s.signing {
        return (s, @cmd.none)
      }
      return (
        { ..s, signing: true, error: "", },
        pending_post("/pending/remove", ({ "id": id } : Json).stringify(), send),
      )
    }
    // The press signs the list as the owner sees it now, and only it.
    Seal => {
      if s.signing {
        return (s, @cmd.none)
      }
      let members = listed_members(s)
      return (
        { ..s, signing: true, error: "", pressed: "", },
        @cmd.perform(why => send(Sealed(why)), () => {
          ceremony("/verdict/propose", "/verdict", members).wait() catch {
            _ => "通行密钥不可用"
          }
        }),
      )
    }
    Copy(text) =>
      return (
        s,
        @cmd.perform(ok => send(Copied(ok)), () => {
          copy(text).wait() catch {
            _ => false
          }
        }),
      )
    Copied(ok) =>
      if ok {
        { ..s, copied: true, }
      } else {
        { ..s, error: "复制失败，请手动选中公钥", }
      }
    Lived(m) => return live_update(s, m, send)
    Arrived(digest) =>
      if s.arrived.contains(digest) {
        s
      } else {
        { ..s, arrived: [..s.arrived, digest], }
      }
    Step(d) =>
      match (s.focus, s.page) {
        (Some(id), _) => {
          let rows = shown(s)
          guard rows.search_by(v => v.id == id) is Some(i) else {
            return (s, @cmd.none)
          }
          return update(s, Open(rows[beside(i, rows.length(), d)].id), send)
        }
        (None, Live) => {
          let scenes = @wire.scenes_in(s.live.variants).map(v => v.id)
          guard scenes.search(s.live.scene()) is Some(i) else {
            return (s, @cmd.none)
          }
          let next = Scene(scenes[beside(i, scenes.length(), d)])
          return live_update(s, next, send)
        }
        _ => s
      }
    Sealed(why) =>
      return (
        { ..s, signing: false, pressed: why, },
        fetch_library(send, query=wanted(s)),
      )
    Decided(why) =>
      return (
        { ..s, signing: false, error: why, },
        fetch_library(send, query=wanted(s)),
      )
    Mark(x, y) =>
      {
        ..s,
        toast: 0,
        draft: Some({
          x,
          y,
          text: s.draft.map(d => d.text).unwrap_or(""),
          token: uuid(),
        }),
      }
    Cancel => { ..s, draft: None, }
    Text(text) => { ..s, draft: s.draft.map(d => { ..d, text, }), }
    Save(edit) => {
      if s.saving {
        return (s, @cmd.none)
      }
      let pin = if edit is Pin(_, _, _, _, _) { s.draft } else { None }
      return (
        { ..s, saving: true, },
        @cmd.perform(ok => send(Saved(ok, pin)), () => {
          post(ToJson::to_json(edit).stringify()).wait() catch {
            _ => -1
          }
        }),
      )
    }
    Saved(ok, pin) => {
      guard ok >= 0 else {
        return (
          { ..s, saving: false, error: "保存失败，请重试", },
          @cmd.none,
        )
      }
      return (
        {
          ..s,
          saving: false,
          draft: if pin == s.draft {
            None
          } else {
            s.draft
          },
          waiting: if ok > 0 && !s.waiting.contains(ok) {
            [..s.waiting, ok]
          } else {
            s.waiting
          },
        },
        fetch_library(send, query=wanted(s)),
      )
    }
    Opened(query, body) => {
      let s = if query == s.asking { { ..s, asking: "", } } else { s }
      // A read the page no longer wants is dropped: the next one follows.
      guard query == wanted(s) else { return (s, @cmd.none) }
      let rows : Array[@review.Version] = if query == "" {
        []
      } else {
        try {
          guard @json.parse(body) is Object(obj) &&
            obj.get("versions") is Some(rows) else {
            fail("missing versions")
          }
          @json.from_json(rows)
        } catch {
          _ => return (s, @cmd.none)
        }
      }
      let opened = match rows {
        [v, ..] => "project=" + encode(v.project)
        [] => query
      }
      let next = {
        ..s,
        opened,
        project: rows,
        versions: merged(s.listed, rows),
      }
      // A version read by its ID can open only once it is here.
      if next.opened != query {
        return navigate(next, next, Follow, send)
      }
      return notify(next, send)
    }
    Loaded(body) => {
      let (projects, rows) : (Array[@review.Listing], Array[@review.Version]) = try {
        guard @json.parse(body) is Object(obj) &&
          obj.get("projects") is Some(projects) &&
          obj.get("versions") is Some(rows) else {
          fail("missing versions")
        }
        (@json.from_json(projects), @json.from_json(rows))
      } catch {
        _ => return ({ ..s, error: unread(body), }, @cmd.none)
      }
      let loaded = {
        ..s,
        projects,
        listed: rows,
        versions: merged(s.project, rows),
        minute: minute(),
        loading: false,
        error: "",
      }
      // The linked note can only receive focus once its version renders.
      if s.loading {
        return navigate(s, read_location(loaded), Follow, send)
      }
      return notify(loaded, send)
    }
    Navigate(page) => {
      let origin = match (s.page, page) {
        (Wall(_), Wall(_)) => s.origin
        _ => s.page
      }
      return go({ ..s, page, origin, focus: None, selected: 0, })
    }
    Open(id) => return go({ ..s, focus: Some(id), selected: 0, })
    Locate(id, selected) => return go({ ..s, focus: Some(id), selected, })
    Discussed(id, discussion) =>
      return go({ ..s, focus: Some(id), selected: 0, discussion, })
    // Opening a version clears any comparison: this one is set after.
    Contrast(before, after) => {
      let (opened, cmd) = go({ ..s, focus: Some(after), selected: 0, })
      return ({ ..opened, compare: true, against: before, }, cmd)
    }
    Filter(filter) => return go({ ..s, filter, })
    Back =>
      if s.focus is Some(_) {
        return go({ ..s, focus: None, selected: 0, })
      } else {
        return go({ ..s, page: s.origin, })
      }
    Follow => return go(read_location(s))
    Mode => { ..s, theme: (s.theme + 1) % 3, }
    Zoom => { ..s, zoom: !s.zoom, }
    Compare => { ..s, compare: !s.compare, }
    Against(id) => { ..s, compare: true, against: id, }
  }
  (next, @cmd.none)
}

///|
fn visible(s : Model) -> Array[@review.Version] {
  match s.page {
    Today | Projects => covered(s).map(c => c.1)
    Stars => s.versions.filter(v => v.favourite)
    Feedback | Live | Signing => s.versions
    // The current version of each screen in each scenario, variant and
    // target, as the library marks it (ADR 0007).
    Wall(name) => s.versions.filter(v => v.project == name && v.current)
  }
}

///|
/// Each project the page lists with its cover, as the overview read them:
/// on Today, those whose latest submission was today.
fn covered(s : Model) -> Array[(@review.Listing, @review.Version)] {
  let rows = []
  for p in s.projects {
    if (s.page != Today || today(p.submitted)) &&
      s.versions.search_by(v => v.id == p.cover) is Some(i) {
      rows.push((p, s.versions[i]))
    }
  }
  rows
}

///|
/// The rows the page shows, and the studio steps through.
fn shown(s : Model) -> Array[@review.Version] {
  let rows = visible(s)
  // A historical revision can sit outside today's entries or the gallery.
  if s.focus is Some(id) &&
    !rows.iter().any(v => v.id == id) &&
    s.versions.search_by(v => v.id == id) is Some(index) {
    rows.push(s.versions[index])
  }
  rows
}

///|
fn render(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  let rows = shown(s)
  let body = if s.loading {
    @h.div(class="empty", "载入中…")
  } else if s.focus is Some(id) && rows.search_by(v => v.id == id) is Some(i) {
    studio(s, rows, i, send)
  } else {
    @h.div([
      mast(s, send),
      match s.page {
        Feedback => inbox(s, send)
        Live => live_page(s, send)
        Signing => signing_page(s, send)
        Wall(name) => wall(s, rows, name, send)
        _ => journal(s, rows, send)
      },
    ])
  }
  @h.div(class="app theme\{s.theme}", [
    body,
    details(s, send),
    toast(s, send),
    if s.error == "" {
      @h.fragment([])
    } else {
      @h.div(class="error", s.error)
    },
  ])
}

///|
fn start() -> @rabbita.Val[@rabbita.Html] {
  let (state, send) = @rabbita.create_state_with_init(
    init=send => {
      (
        {
          versions: [],
          projects: [],
          listed: [],
          opened: "",
          project: [],
          asking: "",
          page: Today,
          origin: Today,
          focus: None,
          theme: 0,
          compare: false,
          against: 0,
          zoom: false,
          draft: None,
          saving: false,
          loading: true,
          filter: filters[0],
          selected: 0,
          details: 0,
          waiting: [],
          toast: 0,
          minute: 0,
          error: "",
          owner: None,
          copied: false,
          flows: [],
          pending: [],
          pressed: "",
          signing: false,
          live: { ..no_live, app: last_app(), },
          only: [],
          discussion: 0,
          fetching: [],
          arrived: [],
        },
        send(Tick),
      )
    },
    subscriptions=(s, send) => {
      @sub.batch([
        @sub.on_url_changed(send.map(_ => Follow)),
        @sub.on_key_down(
          @cmd.Emit(k => {
            let d = arrow_step(
              k.key(),
              [k.alt_key(), k.ctrl_key(), k.meta_key(), k.shift_key()],
              upright=s.page == Live && s.focus is None,
            )
            guard d != 0 && !editing() else { return @cmd.none }
            send(Step(d))
          }),
        ),
      ])
    },
    update=(s, m, send) => {
      let (next, cmd) = update(s, m, send)
      keep_address(s, next, m)
      let (next, fetch) = fetch_originals(next, send)
      (next, @cmd.batch([cmd, fetch]))
    },
  )
  state.view(s => render(s, send))
}

///|
fn main {
  @rabbita.new(start).mount("app")
}

///|
/// The step a key takes through a list: an arrow alone, never one with a
/// modifier `held` (Alt, Ctrl, Meta or Shift); 0 for any other. The arrows
/// are ↑ and ↓ where the list is `upright`, else ← and →.
fn arrow_step(key : String, held : Array[Bool], upright~ : Bool) -> Int32 {
  guard !held.contains(true) else { return 0 }
  match (key, upright) {
    ("ArrowLeft", false) | ("ArrowUp", true) => -1
    ("ArrowRight", false) | ("ArrowDown", true) => 1
    _ => 0
  }
}

///|
/// Focus is where keys are typed (a field, a list of options) or in a
/// dialog: the arrows are theirs, not the page's.
extern "js" fn editing() -> Bool =
  #| () => {
  #|   const e = document.activeElement
  #|   return !!(e && e.matches('input,textarea,select,[contenteditable]')) ||
  #|     !!document.querySelector('dialog[open]')
  #| }
