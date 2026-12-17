///|
fn active(on : Bool) -> String {
  if on {
    " active"
  } else {
    ""
  }
}

///|
fn mast(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  let count = s.versions.fold(init=0, fn(total, v) {
    total + v.annotations.filter(n => n.response == "").length()
  })
  let label = ["跟随系统", "浅色", "深色"][s.theme]
  @h.header(class="mast", [
    @h.button(class="brand", on_click=send(Navigate(Today)), [
      @h.span(class="moon", ""),
      @h.span("Moonlight"),
    ]),
    @h.nav([
      @h.button(
        class=active(s.page == Today),
        on_click=send(Navigate(Today)),
        "今日",
      ),
      @h.button(
        class=active(s.page is (Projects | Wall(_))),
        on_click=send(Navigate(Projects)),
        "项目",
      ),
      @h.button(
        class=active(s.page == Stars),
        on_click=send(Navigate(Stars)),
        "收藏",
      ),
      @h.button(
        class="feedback" + active(s.page == Feedback),
        on_click=send(Navigate(Feedback)),
        [
          @h.span("反馈"),
          if count == 0 {
            @h.fragment([])
          } else {
            @h.span(class="badge", count.to_string())
          },
        ],
      ),
      @h.button(
        class=active(s.page == Live),
        on_click=send(Navigate(Live)),
        "现场",
      ),
      @h.button(
        class="pending" + active(s.page == Signing),
        on_click=send(Navigate(Signing)),
        [
          @h.span("待签名"),
          if s.pending.is_empty() {
            @h.fragment([])
          } else {
            @h.span(class="badge", s.pending.length().to_string())
          },
        ],
      ),
    ]),
    @h.button(class="mode", title="切换外观", on_click=send(Mode), [
      @h.span(label),
      @h.b("◐"),
    ]),
  ])
}

///|
/// A version's thumbnail, read only as it nears the screen: the lists and
/// strips show these (ADR 0011). `loading` is in `attrs` to be set before
/// `src`: Chromium reads a URL that an earlier list has put off as soon as
/// `src` is set, so set after it, opening a version from its project's wall
/// read every thumbnail of the rail.
fn image(v : @review.Version) -> @h.Html {
  @h.img(
    attrs=@h.Attrs::build().loading("lazy"),
    src="/thumb/" + v.digest,
    alt=v.screen,
  )
}

///|
/// A version opened: its original once that `arrived`, its thumbnail until
/// then. The thumbnail's density makes it 1920 px wide to the layout, so it
/// is bounded to the size the original will have.
fn opened_image(v : @review.Version, arrived~ : Bool) -> @h.Html {
  if arrived {
    @h.img(src="/image/" + v.digest, alt=v.screen)
  } else {
    @h.img(srcset="/thumb/\{v.digest} 0.25x", alt=v.screen)
  }
}

///|
fn journal(
  s : Model,
  rows : Array[@review.Version],
  send : @cmd.Emit[Msg],
) -> @h.Html {
  if s.page == Stars {
    return @h.div(class="gallery", [
      @h.h1("收藏"),
      if rows.is_empty() {
        @h.p("还没有收藏的版本")
      } else {
        prints(rows, send)
      },
    ])
  }
  // Each project with its cover, as the overview lists them (ADR 0011).
  let stories = []
  for c in covered(s) {
    let (p, v) = c
    let action = send(Navigate(Wall(v.project)))
    let count = if s.page == Today { p.batch } else { p.versions }
    stories.push(
      @h.article(class="entry", [
        @h.div(class="summary", [
          @h.div(class="line", [
            @h.time(stamp(p.submitted)),
            @h.span("\{count} 个版本"),
          ]),
          @h.h1([@h.button(class="project", on_click=action, v.project)]),
          @h.button(class="read", on_click=action, "查看项目　→"),
        ]),
        @h.div(class="spread", [
          @h.button(class="leaf", title=v.screen, on_click=send(Open(v.id)), [
            image(v),
          ]),
        ]),
      ]),
    )
  }
  @h.div(class="journal", [
    @h.div(class="date", [
      @h.strong(if s.page == Today { "今日手记" } else { "所有项目" }),
      @h.time(date()),
    ]),
    if rows.is_empty() {
      @h.section(class="empty", [
        @h.h2(
          if s.page == Today {
            "今天还没有提交"
          } else {
            "还没有项目"
          },
        ),
        if s.projects.is_empty() {
          @h.code("moonlight ingest Atlas --shot Map=map.png")
        } else {
          @h.button(
            class="read",
            on_click=send(Navigate(Projects)),
            "查看所有项目　→",
          )
        },
      ])
    } else {
      @h.fragment(stories)
    },
  ])
}

///|
fn wall(
  s : Model,
  rows : Array[@review.Version],
  name : String,
  send : @cmd.Emit[Msg],
) -> @h.Html {
  let tabs = s.projects.map(p => {
    @h.button(
      class=active(p.project == name),
      on_click=send(Navigate(Wall(p.project))),
      p.project,
    )
  })
  @h.div(class="gallery", [
    @h.div(class="line path", [
      @h.button(
        class="return",
        on_click=send(Back),
        if s.origin == Today {
          "← 今日手记"
        } else {
          "← 所有项目"
        },
      ),
      @h.div(class="tabs", tabs),
    ]),
    @h.div(class="line", [@h.h1(name), @h.small("\{rows.length()} 幅画面")]),
    prints(rows, send),
    flows(s, name, send),
  ])
}

///|
fn prints(rows : Array[@review.Version], send : @cmd.Emit[Msg]) -> @h.Html {
  @h.div(
    class="prints",
    rows.map(v => {
      @h.article([
        @h.button(class="print", title=v.screen, on_click=send(Open(v.id)), [
          image(v),
        ]),
        @h.div(class="line caption", [
          @h.button(on_click=send(Open(v.id)), v.screen),
          @h.small("v\{v.revision}　\{stamp(v.submitted)}"),
          favourite(v, send),
        ]),
        @h.small(
          (if v.variant == "" { "" } else { v.variant + "　" }) +
          (if v.annotations.is_empty() {
            ""
          } else {
            v.annotations.length().to_string() + " 条标注"
          }),
        ),
      ])
    }),
  )
}
