///|
fn icon(path : String) -> @h.Html {
  @svg.svg(width=22, height=22, view_box="0 0 24 24", [
    @svg.path(d=path, stroke="currentColor", stroke_width=2, fill="none"),
  ])
}

///|
fn tool(
  name : String,
  label : String,
  path : String,
  action : @cmd.Cmd,
  disabled~ : Bool = false,
) -> @h.Html {
  @h.button(
    class="tool " + name,
    title=label,
    attrs=@h.Attrs::build().aria_label(label),
    on_click=action,
    disabled~,
    [icon(path)],
  )
}

///|
fn plate(v : @review.Version) -> @h.Html {
  @h.div(class="plate", [
    @h.div(class="paper", [image(v)]),
    @h.small("v\{v.revision}"),
  ])
}

///|
fn studio(
  s : Model,
  rows : Array[@review.Version],
  i : Int32,
  send : @cmd.Emit[Msg],
) -> @h.Html {
  let v = rows[i]
  let n = rows.length()
  let previous = s.versions.search_by(p => {
    p.project == v.project &&
    p.screen == v.screen &&
    p.revision == v.revision - 1
  })
  let pair = s.compare && previous is Some(_)
  @h.div(class="studio", [
    @h.div(class="bar", [
      @h.button(
        class="back",
        on_click=send(Back),
        match s.page {
          Today => "← 手记"
          Projects => "← 项目"
          Wall(_) => "← 展览"
        },
      ),
      @h.div(class="steps", [
        tool(
          "prev",
          "上一幅",
          "M15 5 L9 12 L15 19",
          send(Open(rows[(i + n - 1) % n].id)),
          disabled=n == 1,
        ),
        @h.span("\{i+1} / \{n}"),
        tool(
          "next",
          "下一幅",
          "M9 5 L15 12 L9 19",
          send(Open(rows[(i + 1) % n].id)),
          disabled=n == 1,
        ),
      ]),
      @h.div(class="tools", [
        tool(
          "compare" + active(pair),
          "对照上一版",
          "M3 5H21V19H3Z M12 2V22",
          send(Compare),
          disabled=previous is None,
        ),
        tool(
          "zoom" + active(s.zoom),
          "缩放",
          "M15 15L21 21 M17 10 A7 7 0 1 1 3 10 A7 7 0 1 1 17 10 M6 10H14 M10 6V14",
          send(Zoom),
        ),
      ]),
    ]),
    @h.div(class="desk", [
      @h.aside(
        class="rail",
        rows.map(row => {
          @h.button(
            class="thumb" + active(row.id == v.id),
            on_click=send(Open(row.id)),
            [image(row), @h.span(row.screen)],
          )
        }),
      ),
      @h.div(
        class="canvas" +
          (if pair { " pair" } else { "" }) +
          (if s.zoom { " zoomed" } else { "" }),
        [
          if s.compare && previous is Some(index) {
            plate(s.versions[index])
          } else {
            @h.fragment([])
          },
          plate(v),
        ],
      ),
      @h.aside(class="notes", [
        @h.small(v.project),
        @h.h2(v.screen),
        @h.time(stamp(v.submitted)),
        @h.p(
          if previous is None {
            "第一个版本"
          } else {
            "第 \{v.revision} 版"
          },
        ),
      ]),
    ]),
  ])
}
