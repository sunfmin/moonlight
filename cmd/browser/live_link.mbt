///|
/// The place of 现场 the page's address names.
fn read_place() -> @wire.Place {
  {
    app: param("app"),
    target: param("target"),
    scenario: param("scenario"),
    variant: param("variant"),
  }
}

///|
/// Names the place `hash` in the page's address, as an entry of its own in
/// the history, or in place of the one there.
extern "js" fn write_place(hash : String, replace : Bool) -> Unit =
  #| (hash, replace) => history[replace ? 'replaceState' : 'pushState'](null, '', location.pathname + location.search + hash)

///|
/// The address of this page at the fragment `hash`.
extern "js" fn address_at(hash : String) -> String =
  #| hash => location.origin + location.pathname + hash

///|
/// Where the page is: where its link leads until it is there, else the app,
/// the platform and, once its session shows one, the scene. An app whose id
/// ends with its provider is named by none (ADR 0019).
fn Live::place(l : Live) -> @wire.Place? {
  if l.link is Some(to) {
    return Some(to)
  }
  guard l.id != "" || l.ended() || picked(l) is Some(_) else { None }
  guard @wire.lasting(l.app) else { Some(@wire.no_place) }
  let place = { ..@wire.no_place, app: l.app, target: l.platform, }
  guard l.variants.get(l.at) is Some(v) && (l.busy || l.state.scenario != "") else {
    Some(place)
  }
  let variant = @review.variant_key(v.variant)
  Some({ ..place, scenario: v.scenario, variant, })
}

///|
/// Keeps the address at what 现场 shows after `m`. Another place is an entry
/// of its own, so Back returns to the one before; where the page itself
/// settled, on an app's first scene or away from a link that led nowhere, it
/// is none.
fn keep_address(before : Model, after : Model, m : Msg) -> Unit {
  guard after.page == Live && after.focus is None else { return }
  guard after.live.place() is Some(now) else { return }
  let was = read_place()
  // An app on its way says less than where it was, until its scene is here.
  guard !now.holds(was) || (now.app == "" && was.app != "") else { return }
  let settled = was.holds(now) || m is Follow || before.live.link is Some(_)
  write_place(now.fragment(), settled)
}

///|
/// Whether the place a link leads to has no provider to open it on yet.
fn Live::waiting(l : Live) -> Bool {
  guard l.link is Some(to) else { return false }
  guard picked(l) is Some(app) else { return true }
  to.target != "" &&
  !app.targets.iter().any(t => t.key == to.target && t.available)
}

///|
/// Goes where the address now leads: in the session open where it is of that
/// app and target, else in another, opened once the app runs and the owner
/// is signed in.
fn Live::follow(
  l : Live,
  to : @wire.Place,
  send : @cmd.Emit[Msg],
) -> (Live, @cmd.Cmd) {
  guard to.app != "" else { return ({ ..l, link: None, }, @cmd.none) }
  guard l.place() != Some(to) else { return (l, @cmd.none) }
  let device = if to.target == "" { l.device } else { to.target }
  let there = { ..l, link: Some(to), device, want: "", viewing: 0, }
  if l.id != "" &&
    l.app == to.app &&
    (to.target == "" || to.target == l.platform) {
    return there.settle(send)
  }
  let known = l.apps.iter().find_first(a => a.id == to.app)
  let next = {
    ..there.outside(known, device),
    app: to.app,
    app_name: known.map(a => a.name).unwrap_or(to.app),
    // What was being opened is not waited for any more.
    round: l.round + 1,
  }
  l.leave(next, send)
}

///|
/// Shows the scene the link names, once the session says which it lists and
/// which it shows: one already shown is not started again. Of one that is
/// gone it says so, and shows the first there is.
fn Live::settle(l : Live, send : @cmd.Emit[Msg]) -> (Live, @cmd.Cmd) {
  guard l.link is Some(to) && !l.variants.is_empty() && l.state.scenario != "" else {
    return (l, @cmd.none)
  }
  let l = { ..l, link: None, }
  guard to.scenario != "" else { return (l, @cmd.none) }
  let named = (v : @wire.Variant) => {
    v.scenario == to.scenario && @review.variant_key(v.variant) == to.variant
  }
  let (at, gone) = if l.variants.get(l.at) is Some(v) && named(v) {
    (l.at, "")
  } else if l.variants.search_by(named) is Some(at) {
    (at, "")
  } else if l.variants.search_by(v => v.scenario == to.scenario) is Some(at) {
    let title = l.variants[at].title
    (
      at,
      if to.variant == "" {
        ""
      } else {
        "「\{title}」已经没有链接里的变体 \{to.variant}，先显示它的第一个"
      },
    )
  } else {
    (
      0,
      "\{l.app_name} 已经没有链接里的场景 \{to.scenario}，先显示它的第一个",
    )
  }
  let v = l.variants[at]
  let shown = !l.busy &&
    v.scenario == l.state.scenario &&
    v.variant == l.state.variant
  // Going on from here keeps this one's look, as if it was chosen.
  let l = { ..l, wish: facets(v.variant), }
  let (next, cmd) = if shown {
    ({ ..l, at, }, @cmd.none)
  } else {
    l.pick(at, send)
  }
  ({ ..next, status: if gone == "" { next.status } else { gone }, }, cmd)
}

///|
/// Whether the session kept as `kept` is of the app and target `link` leads
/// to, or there is no link.
fn fits(kept : String, link : @wire.Place?) -> Bool {
  guard link is Some(to) else { return true }
  let its = @wire.answer_of(kept)
  its.app.id == to.app &&
  (to.target == "" || @review.target_key(its.target) == to.target)
}

///|
/// What the page waits for, where the picture will be.
fn awaited(l : Live, to : @wire.Place) -> String {
  let on = if to.target == "" { "" } else { " 的 " + device_name(to.target) }
  "正在等 \{l.app_name}\{on}：它还没有在运行。它一登记，这里就自己打开链接里的画面。"
}
