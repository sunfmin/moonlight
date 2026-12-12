///|
#derive(Eq)
priv enum Page {
  Today
  Projects
  Stars
  Feedback
  Wall(String)
}

///|
#derive(Eq)
priv struct Model {
  versions : Array[@review.Version]
  page : Page
  origin : Page
  focus : Int32?
  theme : Int32
  compare : Bool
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
  Details(Int32)
  Dismiss(Int32)
  Tick
  Refresh
  Loaded(String)
  Navigate(Page)
  Back
  Open(Int32)
  Mode
  Compare
  Zoom
}

///|
extern "js" fn request() -> @js.Promise[String] =
  #| () => window.moonRead = (window.moonRead || Promise.resolve()).catch(()=>{}).then(() =>
  #|   fetch('/library',{signal:AbortSignal.timeout(8000)}).then(r=>r.ok?r.text():''))

///|
extern "js" fn remember(from : String) -> Unit =
  #| from => (window.moonScroll ??= new Map()).set(from,scrollY)

///|
extern "js" fn restore(to : String) -> Unit =
  #| to => window.scrollTo(0,window.moonScroll?.get(to) || 0)

///|
/// Save while the old list is mounted. Its height can be lost on navigation.
fn switch_scroll(from : String, to : String) -> @cmd.Cmd {
  if from != "" {
    remember(from)
  }
  @cmd.custom_cmd(_ => restore(to), kind=AfterRender)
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
fn key(page : Page) -> String {
  match page {
    Feedback => "feedback"
    Today => "today"
    Stars => "stars"
    Projects => "projects"
    Wall(project) => "project/" + project
  }
}

///|
fn fetch_library(send : @cmd.Emit[Msg]) -> @cmd.Cmd {
  @cmd.perform(t => send(Loaded(t)), () => request().wait() catch { _ => "" })
}

///|
fn update(s : Model, m : Msg, send : @cmd.Emit[Msg]) -> (Model, @cmd.Cmd) {
  let next = match m {
    Tick =>
      return (
        s,
        @cmd.batch([fetch_library(send), @cmd.delay(send(Tick), 1200)]),
      )
    Filter(filter) => { ..s, filter, }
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
    Locate(version, id) => {
      remember(key(s.page))
      return (
        {
          ..s,
          focus: Some(version),
          selected: id,
          draft: None,
          zoom: false,
          compare: false,
        },
        @cmd.custom_cmd(_ => locate(id), kind=AfterRender),
      )
    }
    Refresh => return (s, fetch_library(send))
    Mark(x, y) =>
      {
        ..s,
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
        fetch_library(send),
      )
    }
    Loaded(body) => {
      let rows : Array[@review.Version] = try {
        guard @json.parse(body) is Object(obj) &&
          obj.get("versions") is Some(rows) else {
          fail("missing versions")
        }
        @json.from_json(rows)
      } catch {
        _ =>
          return (
            {
              ..s,
              loading: false,
              error: "读取失败，请检查本地服务",
            },
            @cmd.none,
          )
      }
      return notify(
        { ..s, versions: rows, minute: minute(), loading: false, error: "", },
        send,
      )
    }
    Navigate(page) => {
      let scroll = switch_scroll(key(s.page), key(page))
      let origin = match (s.page, page) {
        (Wall(_), Wall(_)) => s.origin
        _ => s.page
      }
      return (
        { ..s, page, origin, focus: None, },
        @cmd.batch([scroll, fetch_library(send)]),
      )
    }
    Open(id) => {
      let scroll = switch_scroll(
        if s.focus is None {
          key(s.page)
        } else {
          ""
        },
        "",
      )
      return (
        {
          ..s,
          draft: None,
          selected: 0,
          focus: Some(id),
          zoom: false,
          compare: false,
        },
        scroll,
      )
    }
    Back =>
      if s.focus is Some(_) {
        return ({ ..s, focus: None, }, switch_scroll("", key(s.page)))
      } else {
        return (
          { ..s, page: s.origin, },
          switch_scroll(key(s.page), key(s.origin)),
        )
      }
    Mode => { ..s, theme: (s.theme + 1) % 3, }
    Zoom => { ..s, zoom: !s.zoom, }
    Compare => { ..s, compare: !s.compare, }
  }
  (next, @cmd.none)
}

///|
fn visible(s : Model) -> Array[@review.Version] {
  match s.page {
    Today => s.versions.filter(v => today(v.submitted))
    Stars => s.versions.filter(v => v.favourite)
    Feedback | Projects => s.versions
    Wall(name) => {
      let seen : Map[String, Bool] = Map([])
      s.versions.filter(v => {
        if v.project != name || seen.contains(v.screen) {
          return false
        }
        seen[v.screen] = true
        true
      })
    }
  }
}

///|
fn render(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  let rows = visible(s)
  // A historical revision can sit outside today's entries or the gallery.
  if s.focus is Some(id) &&
    !rows.iter().any(v => v.id == id) &&
    s.versions.search_by(v => v.id == id) is Some(index) {
    rows.push(s.versions[index])
  }
  let body = if s.loading {
    @h.div(class="empty", "载入中…")
  } else if s.focus is Some(id) && rows.search_by(v => v.id == id) is Some(i) {
    studio(s, rows, i, send)
  } else {
    @h.div([
      mast(s, send),
      match s.page {
        Feedback => inbox(s, send)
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
          page: Today,
          origin: Today,
          focus: None,
          theme: 0,
          compare: false,
          zoom: false,
          draft: None,
          saving: false,
          loading: true,
          filter: "全部",
          selected: 0,
          details: 0,
          waiting: [],
          toast: 0,
          minute: 0,
          error: "",
        },
        send(Tick),
      )
    },
    update~,
  )
  state.view(s => render(s, send))
}

///|
fn main {
  @rabbita.new(start).mount("app")
}
