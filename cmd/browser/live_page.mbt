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
/// A turn of the wheel over the frame, as fractions of its size.
extern "js" fn wheel_by(e : @dom.WheelEvent, part : Int32) -> Double =
  #| (e, part) => {
  #|   e.preventDefault()
  #|   const r = e.currentTarget.getBoundingClientRect(), unit = e.deltaMode === 1 ? 16 : 1
  #|   return [(e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height,
  #|     e.deltaX * unit / r.width, e.deltaY * unit / r.height][part]
  #| }

///|
/// Whether a key in a note's field hands the notes over: Enter alone, and
/// not the one that ends a word being composed.
extern "js" fn submits(e : @dom.KeyboardEvent) -> Bool =
  #| e => {
  #|   const yes = e.key === 'Enter' && !e.shiftKey && !e.isComposing && e.keyCode !== 229
  #|   if (yes) e.preventDefault()
  #|   return yes
  #| }

///|
/// Goes to `hash` in this page, as a link would: the page follows it.
extern "js" fn follow(hash : String) -> Unit =
  #| hash => { location.hash = hash }

///|
/// The platforms the owner's apps ship on, always shown in this order.
let devices : Array[(String, String)] = [
  ("ios/iphone", "iPhone"),
  ("ipados/ipad", "iPad"),
  ("macos/mac", "Mac"),
]

///|
/// A platform by its device, as the owner calls it.
fn device_name(key : String) -> String {
  match devices.iter().find_first(d => d.0 == key) {
    Some(d) => d.1
    None => @review.target_label(key)
  }
}

///|
/// 现场, the workbench: the apps and their scenes, the picture fitted whole,
/// the notes (ADR 0018).
fn live_page(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  let l = s.live
  if l.connected == Some(false) && l.notes.is_empty() && l.link is None {
    return @h.section(class="live", [
      @h.h2("现场"),
      status(l),
      @h.p(
        class="unconnected",
        "这个 Moonlight 还没有接 App，现场打不开，也无需登录。启动一个：tide-xcode live <dir>，<dir> 是 App 的目录；它登记后几秒内出现在这里，Moonlight 不用重启。不登记的提供方，用 moonlight serve --provider http://127.0.0.1:PORT 重新启动来接，PORT 是它打印的端口。",
      ),
    ])
  }
  @h.section(class="live bench", [
    @h.aside(
      class="column tree",
      [
        @h.input(
          class="find",
          value=l.find,
          placeholder="找 App 或场景",
          on_input=send.map(t => Lived(Find(t))),
          attrs=@h.Attrs::build()
            .aria_label("找 App 或场景")
            .on_focus(_ => send(Lived(Catalogue))),
        ),
        ..tree(l, send),
      ],
    ),
    @h.div(class="middle", [bar(l, send), go_on(l, send), stage(l, send)]),
    @h.aside(class="column side", [
      heading(l),
      if l.gated() {
        @h.fragment([])
      } else {
        status(l)
      },
      typing(l, send),
      notes(l, send),
      tools(l, send),
    ]),
  ])
}

///|
fn status(l : Live) -> @h.Html {
  if l.status == "" {
    @h.fragment([])
  } else {
    @h.p(class="status", l.status)
  }
}

///|
/// Every app with its mark, name and platforms, the chosen one opened to its
/// scenes; under a search, the apps it names and the scenes it finds in any.
fn tree(l : Live, send : @cmd.Emit[Msg]) -> Array[@h.Html] {
  let words = l.find.trim().to_lower()
  let rows = []
  for app in l.apps {
    let shown = app.id == l.app
    let known = match l.scenes {
      Some(all) =>
        all
        .iter()
        .find_first(a => a.app == app.id)
        .map(a => a.scenes)
        .unwrap_or([])
      None => []
    }
    let scenes = if shown && !l.variants.is_empty() {
      @wire.scenes_in(l.variants)
    } else {
      known
    }
    let named = app.name.to_lower().contains(words)
    let found = scenes.filter(v => v.title.to_lower().contains(words))
    let scenes = if shown && named && found.is_empty() {
      scenes
    } else if shown || words != "" {
      found
    } else {
      []
    }
    guard named || !scenes.is_empty() else { continue }
    let platforms = app.targets
      .filter(t => t.available)
      .map(t => device_name(t.key))
      .join(" ")
    rows.push(
      @h.button(
        class="app-row" + active(shown),
        on_click=send(Lived(App(app.id, ""))),
        [
          @h.span(class="mark tint\{tint(app.name)}", initials(app.name)),
          @h.span(class="name", app.name),
          @h.small(platforms),
        ],
      ),
    )
    if !scenes.is_empty() {
      rows.push(
        @h.div(
          class="scenes",
          scenes.map(scene => {
            @h.button(
              class="scene" + active(shown && scene.id == l.scene()),
              on_click=send(
                Lived(
                  if shown && l.id != "" {
                    Scene(scene.id)
                  } else {
                    App(app.id, scene.id)
                  },
                ),
              ),
              scene.title,
            )
          }),
        ),
      )
    }
  }
  if words != "" {
    let said = match l.scenes {
      _ if !l.entered => "登录后才能搜到每个 App 的场景"
      Some([]) => "正在读每个 App 的场景…"
      None => "别的 App 的场景没读到，再点一下搜索框重试"
      Some(_) if rows.is_empty() => "没有匹配的 App 或场景"
      _ => ""
    }
    if said != "" {
      rows.push(@h.p(class="hint", said))
    }
  }
  rows
}

///|
/// An app's mark: the capitals of its name, or its first letter.
fn initials(name : String) -> String {
  let capitals = name
    .iter()
    .filter(c => c >= 'A' && c <= 'Z')
    .take(2)
    .to_array()
  match (capitals, name.iter().next()) {
    ([], Some(c)) => c.to_string().to_upper()
    (all, _) => String::from_array(all)
  }
}

///|
/// Which of the marks' tints an app has: always the same by its name.
fn tint(name : String) -> Int32 {
  let mut sum = 7
  for c in name {
    sum = (sum * 31 + c.to_int()) % 9973
  }
  sum % 6
}

///|
/// One choice among a few, each `(label, chosen, why not, message)`.
fn segments(
  class : String,
  rows : Array[(String, Bool, String?, LiveMsg)],
  send : @cmd.Emit[Msg],
) -> @h.Html {
  @h.div(
    class="segments " + class,
    rows.map(row => {
      let (label, chosen, refused, message) = row
      @h.button(
        class=active(chosen).trim().to_owned(),
        disabled=refused is Some(_),
        title=refused.unwrap_or(""),
        on_click=send(Lived(message)),
        label,
      )
    }),
  )
}

///|
/// What is shown of the app: the platform, the appearance, whatever else the
/// scene's variants differ in, and whether the frame takes notes or acts.
fn bar(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  let targets = picked(l).map(a => a.targets).unwrap_or([])
  let keys = [
    ..devices.map(d => d.0),
    ..targets
    .filter(t => t.available && !devices.iter().any(d => d.0 == t.key))
    .map(t => t.key),
  ]
  let platforms = keys.map(key => {
    let row = targets.iter().find_first(t => t.key == key)
    let why = match row {
      Some({ available: true, .. }) => None
      Some({ remedy, .. }) if remedy != "" => Some(remedy)
      _ => Some("这个 App 没有这个平台")
    }
    (device_name(key), key == l.platform, why, Platform(key))
  })
  let now = l.variants.get(l.at).map(v => facets(v.variant))
  let rows = l.variants
    .filter(v => v.scenario == l.scene())
    .map(v => facets(v.variant))
  let values = (i : Int32) => {
    let seen : Array[String] = []
    for row in rows {
      if !seen.contains(row[i]) {
        seen.push(row[i])
      }
    }
    seen
  }
  let looks = values(0)
  let appearance = [("light", "浅色"), ("dark", "深色")].map(look => {
    let why = if looks.contains(look.0) {
      None
    } else {
      Some("这个场景没有" + look.1)
    }
    (look.1, now is Some(n) && n[0] == look.0, why, Facet(0, look.0))
  })
  let rest = []
  for i, name in ["", "语言", "字号", "尺寸", "变体"] {
    guard i > 0 else { continue }
    // An id tells apart only what the others cannot.
    let options = if i == 4 && now is Some(n) {
      rows.filter(r => r[:4] == n[:4]).map(r => r[4])
    } else {
      values(i)
    }
    guard options.length() > 1 else { continue }
    rest.push(
      @h.select(
        class="facet",
        on_change=send.map(v => Lived(Facet(i, v))),
        attrs=@h.Attrs::build().aria_label(name),
        options.map(v => {
          @h.option(
            value=v,
            selected=now is Some(n) && n[i] == v,
            if v == "" {
              name + "：默认"
            } else {
              v
            },
          )
        }),
      ),
    )
  }
  let modes = [
    ("标注", !l.operating, None, Operate(false)),
    ("操作 App", l.operating, None, Operate(true)),
  ]
  @h.div(
    class="choices",
    [
      segments("platform", platforms, send),
      segments("appearance", appearance, send),
      ..rest,
      segments("mode", modes, send),
      @h.small(class="keys", "↑ ↓ 换场景"),
    ],
  )
}

///|
/// The frame, whole in the space left at any size of the window: the app's,
/// or the marked one the owner is on.
fn stage(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  let frame = l.shows()
  let (src, state) = match frame {
    Some(f) => (f.picture, f.state)
    None => (l.picture, l.state)
  }
  if l.gated() {
    return @h.div(class="stand", [gate(l, send)])
  }
  guard src != "" else {
    return @h.div(class="stand", [@h.p(class="empty", "载入画面…")])
  }
  let attrs = @h.Attrs::build()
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
    .on_pointercancel(_ => send(Lived(Abandon)))
  if l.operating {
    attrs.on_wheel(e => {
      send(
        Lived(
          Turn({
            x: wheel_by(e, 0),
            y: wheel_by(e, 1),
            dx: wheel_by(e, 2) * state.width,
            dy: wheel_by(e, 3) * state.height,
          }),
        ),
      )
    })
    |> ignore
  }
  let mark = (n : LiveNote, number) => {
    marker(n.x, n.y, n.width, n.height, number)
  }
  let marks = []
  for i, n in l.notes {
    if n.frame == l.viewing {
      marks.push(mark(n, (i + 1).to_string()))
    }
  }
  if l.drawing is Some(d) {
    marks.push(mark(shaped(d, d.x + d.width, d.y + d.height, state), ""))
  }
  let ratio = if state.width > 0.0 && state.height > 0.0 {
    state.width / state.height
  } else {
    1.0
  }
  let mode = if l.operating { " operating" } else { "" }
  let busy = if l.busy && frame is None { " busy" } else { "" }
  @h.div(class="stand", [
    @h.div(
      class="screen" + mode + busy + active(frame is Some(_)),
      style=["--ratio:\{ratio}"],
      attrs~,
      [@h.img(src~, alt="现场画面"), ..marks],
    ),
    if frame is Some(_) {
      @h.p(class="frozen", [
        @h.text("标注时的画面"),
        @h.button(
          class="resume",
          on_click=send(Lived(Resume)),
          "回到实时画面",
        ),
      ])
    } else {
      @h.fragment([])
    },
  ])
}

///|
/// How to go on from a session that ended under the page: one sign-in, back
/// to the same scene (ADR 0017). The notes lie on frames of their own.
fn go_on(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  guard l.ended() else { return @h.fragment([]) }
  let kept = if l.notes.is_empty() {
    ""
  } else {
    "，没发出的 \{l.notes.length()} 条标注还在"
  }
  @h.div(class="resume-session", [
    @h.p(
      "Moonlight 换了新版本，或提供方重新启动了。继续会回到 \{l.app_name} · \{l.title()} · \{@review.variant_label(l.state.variant)}\{kept}。",
    ),
    @h.button(
      class="start",
      disabled=l.busy || picked(l) is None,
      on_click=send(Lived(Start)),
      "用通行密钥继续",
    ),
  ])
}

///|
/// Whether there is no frame to show, the app's or a marked one: the page
/// shows how to open one.
fn Live::gated(l : Live) -> Bool {
  l.shows() is None && l.id == "" && !l.ended()
}

///|
/// In place of the frame while no session is open: how to open one.
fn gate(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  if l.busy {
    return @h.p(class="empty", "正在打开 \{l.app_name}…")
  }
  if l.link is Some(to) && l.connected is Some(_) && l.waiting() {
    return @h.div(class="gate", [
      status(l),
      @h.p(class="awaited", awaited(l, to)),
      if l.entered {
        @h.fragment([])
      } else {
        @h.button(
          class="start",
          on_click=send(Lived(Start)),
          "先用通行密钥登录",
        )
      },
    ])
  }
  let chosen = picked(l) is Some(_)
  let none = l.connected is Some(_) && l.apps.is_empty()
  @h.div(class="gate", [
    status(l),
    if l.entered {
      @h.fragment([])
    } else {
      @h.p(
        "看任何一个在运行的 App 的真实画面，直接在上面写意见；也可以切到「操作 App」点它。只有你用通行密钥打开的会话听你的，代理各自开自己的。",
      )
    },
    if !chosen && !l.apps.is_empty() {
      @h.p(class="choose", "先在左边选一个 App")
    } else {
      @h.fragment([])
    },
    @h.button(
      class="start",
      disabled=l.connected is None || (!chosen && !none),
      on_click=send(Lived(Start)),
      if l.entered {
        "重新打开"
      } else {
        "用通行密钥开始"
      },
    ),
  ])
}

///|
/// The app, the platform and the scene shown, and what the last press did.
fn heading(l : Live) -> @h.Html {
  let (name, platform, title, variant) = match l.shows() {
    Some(f) => (f.app_name, f.platform, f.title, f.state.variant)
    None => (l.app_name, l.platform, l.title(), l.state.variant)
  }
  guard name != "" || title != "" else {
    return @h.div(class="identity", [@h.strong(class="app-name", "现场")])
  }
  @h.div(class="identity", [
    @h.strong(class="app-name", name),
    @h.span(if platform == "" { "" } else { " · " + device_name(platform) }),
    @h.p(class="title", title),
    @h.small(@review.variant_label(variant)),
    if l.pressed == "" {
      @h.fragment([])
    } else {
      @h.p(class="pressed", attrs=@h.Attrs::build().role("status"), l.pressed)
    },
  ])
}

///|
/// The field last pressed in 操作 App, where typing goes, while the scene
/// has it.
fn typing(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  guard l.operating &&
    l.controls
    .iter()
    .find_first(c => c.semantic == l.target && c.semantic != "")
    is Some(field) else {
    return @h.fragment([])
  }
  @h.form(class="type", on_submit=send(Lived(Typed)), [
    @h.input(
      value=l.text,
      placeholder="输入到「\{field.label}」",
      on_input=send.map(t => Lived(Type(t))),
    ),
    @h.button(type_="submit", disabled=l.busy || l.text == "", "输入"),
  ])
}

///|
/// Every note made so far, each its number, which leads back to its frame,
/// its words, and where it was made when that is not the frame shown; then
/// what to do with them all. Before any, how to make one, or why this
/// session cannot be annotated; after a sending, the link to what it filed.
fn notes(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  let sent = if l.sent.is_empty() {
    @h.fragment([])
  } else {
    @h.div(
      class="sent",
      [
        @h.button(
          type_="button",
          class="view",
          on_click=then(() => {
            follow(
              "#page=feedback&notes=" + l.sent.map(i => i.to_string()).join(","),
            )
          }),
          "已保存 · \{l.sent.length()} 条 → 查看",
        ),
        ..l.saved_projects.map(name => @h.small(name)),
      ],
    )
  }
  let why = if l.annotation == "" || l.viewing != 0 {
    @h.fragment([])
  } else {
    @h.p(class="remedy", l.annotation)
  }
  if l.notes.is_empty() {
    let hint = if l.id == "" || l.annotation != "" {
      ""
    } else if l.operating {
      "现在点画面就是点 App，滚轮滚动指针下的内容。切回「标注」再写意见。"
    } else {
      "在画面上点一下放一个点，拖一下画一个框。换场景、换平台、换 App，标注都留着，最后一起发。"
    }
    return @h.div(class="annotate", [sent, why, @h.p(class="hint", hint)])
  }
  let place = (f : Marked) => {
    "\{f.app_name} · \{device_name(f.platform)} · \{f.title}"
  }
  let idle = l.sending == 0
  let rows = l.notes.mapi((i, n) => {
    let frame = l.marked.iter().find_first(f => f.id == n.frame)
    let refused = match frame {
      Some({ why, .. }) if why != "" => why
      _ => n.why
    }
    @h.li([
      @h.button(
        type_="button",
        class="number",
        title="回到这一帧",
        on_click=send(Lived(Return(i))),
        (i + 1).to_string(),
      ),
      @h.div([
        @h.textarea(
          value=n.text,
          rows=2,
          maxlength=500,
          placeholder=if n.width == 0.0 {
            "这一点的问题"
          } else {
            "这一块的问题"
          },
          on_input=send.map(t => Lived(Write(i, t))),
          attrs=@h.Attrs::build().on_keydown(e => {
            if submits(e) {
              send(Lived(Hand))
            } else {
              @cmd.none
            }
          }),
          "",
        ),
        match frame {
          Some(f) if f.id != l.viewing => @h.small(class="place", place(f))
          _ => @h.fragment([])
        },
        if refused == "" {
          @h.fragment([])
        } else {
          @h.p(class="refused", refused)
        },
      ]),
      @h.button(
        type_="button",
        class="drop",
        title="删掉这条",
        disabled=!idle,
        on_click=send(Lived(Drop(i))),
        "×",
      ),
    ])
  })
  let copied = if l.context == "" {
    @h.fragment([])
  } else if l.copied {
    let all = l.discussions.map(d => "#\{d}").join("、")
    @h.p(class="copied", [
      @h.strong("已复制"),
      @h.small(
        "讨论 \{all}：粘贴给你的代理，它会把方案、决定和改动记回这里",
      ),
    ])
  } else {
    @h.div(class="copied", [
      @h.small("剪贴板不可用，请手动复制："),
      @h.code(class="context", l.context),
    ])
  }
  @h.div(class="annotate", [
    sent,
    why,
    @h.ol(class="marked-notes", rows),
    copied,
    @h.div(class="line", [
      @h.button(
        class="discard",
        disabled=!idle,
        on_click=send(Lived(Discard)),
        "全部放弃",
      ),
      @h.button(
        class="save-notes",
        disabled=!l.ready(),
        on_click=send(Lived(SaveNotes)),
        "发反馈",
      ),
      @h.button(
        class="hand",
        disabled=!l.selected(),
        on_click=send(Lived(Hand)),
        "复制上下文",
      ),
    ]),
  ])
}

///|
/// What is needed now and then: the host that draws the frame, the scene
/// started again, the recording, the link to what is shown.
fn tools(l : Live, send : @cmd.Emit[Msg]) -> @h.Html {
  guard l.id != "" else { return @h.fragment([]) }
  let host = match @review.host_label(l.state.observation) {
    "" =>
      match @review.host_label({ "runtime": l.runtime }) {
        "" => "未知"
        runtime => runtime
      }
    observed => observed
  }
  let linked = @wire.lasting(l.app)
  let drawn = "目标 \{@review.target_label(l.platform)}　实际宿主 \{host}"
  @h.div(class="host", [
    // All a host says it only approximates can be long: the rest on hover.
    @h.small(class="drawn", title=drawn, drawn),
    if l.platform == "" {
      @h.small(
        class="ineligible",
        "未绑定平台：标注的画面只作历史，不能认可，意见照常保存在 Moonlight",
      )
    } else {
      @h.fragment([])
    },
    @h.div(class="line", [
      @h.button(
        class="reload",
        disabled=l.busy,
        on_click=send(Lived(Renew("reload"))),
        "重载",
      ),
      @h.button(
        class="reset",
        disabled=l.busy,
        on_click=send(Lived(Renew("reset"))),
        "重置",
      ),
      @h.button(
        class="export",
        title="导出录制为 JSON",
        on_click=send(Lived(Export)),
        "导出录制",
      ),
      @h.button(
        class="link",
        disabled=!linked,
        title=if linked {
          "复制打开这个画面的链接"
        } else {
          "提供方没说它是哪个 App，重启后就认不出来，所以没有链接"
        },
        on_click=send(Lived(Link)),
        "复制链接",
      ),
    ]),
  ])
}
