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
/// What can stand beside `v`: its other revisions, and the same screen,
/// scenario and variant from another host or of unknown provenance, each
/// labelled with where it was rendered (ADR 0007).
fn others(s : Model, v : @review.Version) -> Array[@review.Version] {
  s.versions.filter(p => {
    p.id != v.id &&
    (
      p.id == s.against ||
      (
        p.project == v.project &&
        p.screen == v.screen &&
        p.scenario == v.scenario &&
        p.variant == v.variant
      )
    )
  })
}

///|
/// The version compared beside `v`: the one chosen, else its previous
/// revision.
fn previous(s : Model, v : @review.Version) -> @review.Version? {
  let others = others(s, v)
  match others.iter().find_first(p => p.id == s.against) {
    Some(_) as chosen => chosen
    None =>
      others
      .iter()
      .find_first(p => {
        p.subject() == v.subject() && p.revision == v.revision - 1
      })
  }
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
  let history = s.versions.filter(p => p.subject() == v.subject())
  let others = others(s, v)
  let previous = previous(s, v)
  let pair = s.compare && previous is Some(_)
  @h.div(class="studio", [
    @h.div(class="bar", [
      @h.button(
        class="back",
        on_click=send(Back),
        match s.page {
          Feedback => "← 反馈"
          Stars => "← 收藏"
          Today => "← 手记"
          Projects => "← 项目"
          Wall(_) => "← 展览"
          Live => "← 现场"
          Signing => "← 待签名"
        },
      ),
      @h.div(class="tools", [
        tool(
          "compare" + active(pair),
          "对照",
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
        favourite(v, send),
        verdict_tool(
          s,
          v.standing,
          v.subject(),
          v.id,
          send,
          eligible=v.eligibility == "",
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
          if s.compare && previous is Some(p) {
            plate(p, None, send, false, arrived=s.arrived.contains(p.digest))
          } else {
            @h.fragment([])
          },
          plate(
            v,
            s.draft,
            send,
            true,
            arrived=s.arrived.contains(v.digest),
            selected=s.selected,
            discussion=s.discussion,
          ),
        ],
      ),
      @h.aside(class="notes", [
        steps(i, n, send),
        @h.small(v.project),
        @h.h2(v.screen),
        if v.scenario == "" && v.variant == "" {
          @h.fragment([])
        } else {
          @h.small(class="variant", scope(v))
        },
        @h.time(stamp(v.submitted)),
        provenance(v),
        verdict_note(v.standing, scope(v), send, legacy=v.approved),
        if history.length() == 1 {
          @h.p("第一个版本")
        } else {
          @h.div(
            class="history",
            history.map(p => {
              @h.button(
                class=active(p.id == v.id),
                on_click=send(Open(p.id)),
                "v" + p.revision.to_string(),
              )
            }),
          )
        },
        if others.is_empty() {
          @h.fragment([])
        } else {
          @h.div(
            class="against",
            attrs=@h.Attrs::build().aria_label("对照"),
            [
              @h.small("对照"),
              ..others.map(p => {
                @h.button(
                  class=active(pair && previous.map(p => p.id) == Some(p.id)),
                  title=host(p),
                  on_click=send(Against(p.id)),
                  "v\{p.revision} · \{origin(p)}",
                )
              }),
            ],
          )
        },
        panel(s, v, send),
      ]),
    ]),
  ])
}

///|
/// Where a version was rendered, briefly: its target, or that it has none.
fn origin(v : @review.Version) -> String {
  if v.target == "" {
    "旧图"
  } else {
    @review.target_label(v.target) +
    (match (v.eligibility, @review.environment_of(v.observation)) {
      ("", "compatibility") => " · 兼容模式"
      ("", _) => ""
      _ => " · 不可认可"
    })
  }
}

///|
/// Where a version was rendered, in full: target, the runtime the provider
/// observed, scale, text category and limitations.
fn host(v : @review.Version) -> String {
  let observed = @review.host_label(v.observation)
  [
    "目标 " + @review.target_label(v.target),
    if observed == "" {
      "实际宿主未知"
    } else {
      "实际宿主 " + observed
    },
  ].join("　")
}

///|
/// A version's provenance, and whether it can stand for its target: one
/// that cannot is labelled so, and kept as history (ADR 0007).
fn provenance(v : @review.Version) -> @h.Html {
  @h.div(
    class="provenance" + (if v.eligibility == "" { "" } else { " ineligible" }),
    [
      @h.small(host(v)),
      if v.eligibility == "" &&
        @review.environment_of(v.observation) == "compatibility" {
        @h.p(
          "兼容模式的证据，不是真机：项目选择让它代表这个目标，近似之处见上",
        )
      } else if v.eligibility == "" {
        @h.fragment([])
      } else {
        @h.p("不可用于认可：" + @review.eligibility_label(v.eligibility))
      },
    ],
  )
}

///|
/// Where `d` steps from `i` among `n`, wrapping at both ends.
fn beside(i : Int32, n : Int32, d : Int32) -> Int32 {
  (i + n + d % n) % n
}

///|
/// The previous and the next of `n`, and which one of them `i` is: the
/// same on every screen that steps through a list.
fn steps(i : Int32, n : Int32, send : @cmd.Emit[Msg]) -> @h.Html {
  guard n > 0 else { return @h.fragment([]) }
  @h.div(class="steps", [
    tool(
      "prev",
      "上一个",
      "M15 5 L9 12 L15 19",
      send(Step(-1)),
      disabled=n == 1,
    ),
    @h.span("\{i + 1} / \{n}"),
    tool(
      "next",
      "下一个",
      "M9 5 L15 12 L9 19",
      send(Step(1)),
      disabled=n == 1,
    ),
  ])
}
