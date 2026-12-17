///|
fn key(page : Page) -> String {
  match page {
    Feedback => "feedback"
    Today => "today"
    Stars => "stars"
    Projects => "projects"
    Wall(project) => "project/" + project
    Live => "live"
    Signing => "signing"
  }
}

///|
extern "js" fn remember(from : String) -> Unit =
  #| from => (window.moonScroll ??= new Map()).set(from,scrollY)

///|
extern "js" fn restore(to : String) -> Unit =
  #| to => window.scrollTo(0,window.moonScroll?.get(to) || 0)

///|
/// URLSearchParams escapes project names, including fragment delimiters.
extern "js" fn push_location(
  page : String,
  projects : Bool,
  version : Int32,
  note : Int32,
  filter : String,
) -> Unit =
  #| (page,projects,version,note,filter) => {
  #|   const params=new URLSearchParams([
  #|     ['page',page!=='today' && page], ['from',projects && 'projects'],
  #|     ['version',version], ['note',note], ['filter',filter]
  #|   ].filter(([,value])=>value))
  #|   const hash=params.size?'#'+params:''
  #|   if(hash!==location.hash)history.pushState(null,'',location.pathname+location.search+hash)
  #| }

///|
extern "js" fn param(name : String) -> String =
  #| name => new URLSearchParams(location.hash.slice(1)).get(name) || ''

///|
extern "js" fn positive_id(value : String) -> Int32 =
  #| value => /^\d+$/.test(value) && +value <= 2147483647 ? +value : 0

///|
fn read_location(s : Model) -> Model {
  let page = match param("page") {
    "projects" => Projects
    "stars" => Stars
    "feedback" => Feedback
    "live" => Live
    "signing" => Signing
    p if p.strip_prefix("project/") is Some(name) => Wall(name.to_owned())
    _ => Today
  }
  let origin = if param("from") == "projects" { Projects } else { Today }
  let id = positive_id(param("version"))
  let (focus, selected) = if id > 0 {
    (Some(id), positive_id(param("note")))
  } else {
    (None, 0)
  }
  let name = param("filter")
  let filter = if filters.contains(name) { name } else { filters[0] }
  let only = if page == Feedback {
    param("notes")
    .split(",")
    .map(id => positive_id(id.to_owned()))
    .filter(id => id > 0)
    .collect()
  } else {
    []
  }
  { ..s, page, origin, focus, selected, filter, only, details: 0, }
}

///|
fn navigate(
  s : Model,
  next : Model,
  m : Msg,
  send : @cmd.Emit[Msg],
) -> (Model, @cmd.Cmd) {
  if m is Follow {
    if s.details != 0 {
      dialog(0)
    }
  } else {
    let projects = next.page is Wall(_) && next.origin == Projects
    let filter = if next.page == Feedback && next.filter != filters[0] {
      next.filter
    } else {
      ""
    }
    let version = next.focus.unwrap_or(0)
    push_location(key(next.page), projects, version, next.selected, filter)
  }
  // Save the list position before rendering a potentially shorter page.
  if s.focus is None && !s.loading {
    remember(key(s.page))
  }
  let scroll = @cmd.custom_cmd(
    _ => {
      if next.selected != 0 {
        locate(next.selected)
      } else {
        restore(if next.focus is None { key(next.page) } else { "" })
      }
    },
    kind=AfterRender,
  )
  // Only following a link keeps the notes it names.
  let only = if m is Follow { next.only } else { [] }
  let next = {
    ..next,
    draft: None,
    zoom: false,
    compare: false,
    against: 0,
    only,
  }
  // However the live page is entered, its polls start; leaving ends them.
  let polls = if next.page == Live && s.page != Live {
    send(Lived(Poll))
  } else {
    @cmd.none
  }
  // A link to one scene of 现场, or the history's, is gone to (ADR 0019).
  let (next, went) = if m is Follow && next.page == Live && next.focus is None {
    let (live, went) = next.live.follow(read_place(), send)
    ({ ..next, live, }, went)
  } else {
    (next, @cmd.none)
  }
  // A project's versions are read when it is opened (ADR 0011).
  let query = wanted(next)
  let (next, read) = if m is Navigate(_) {
    (next, fetch_library(send, query~))
  } else if query != next.opened && query != next.asking {
    ({ ..next, asking: query, }, fetch_project(send, query))
  } else {
    (next, @cmd.none)
  }
  (next, @cmd.batch([scroll, polls, went, read]))
}
