///|
#derive(Eq)
priv struct Draft {
  x : Double
  y : Double
  text : String
  token : String
}

///|
extern "js" fn uuid() -> String =
  #| () => crypto.randomUUID()

///|
extern "js" fn post(body : String) -> @js.Promise[Int32] =
  #| body => fetch('/review',{method:'POST',body,headers:{'Content-Type':'application/json','X-Moonlight':'review'}}).then(async r=>r.ok?((await r.json()).annotation||0):-1)

///|
extern "js" fn fraction(e : @dom.MouseEvent, horizontal : Bool) -> Double =
  #| (e,horizontal) => {
  #|   const rect=e.currentTarget.getBoundingClientRect()
  #|   return horizontal ? (e.clientX-rect.left)/rect.width : (e.clientY-rect.top)/rect.height
  #| }

///|
fn favourite(v : @review.Version, send : @cmd.Emit[Msg]) -> @h.Html {
  tool(
    "heart" + active(v.favourite),
    if v.favourite {
      "取消收藏"
    } else {
      "收藏此版"
    },
    "M12 20L4 12C-2 5 7 0 12 7C17 0 26 5 20 12Z",
    send(Save(Favourite(v.id, !v.favourite))),
  )
}

///|
fn position(x : Double, y : Double) -> Array[String] {
  ["left:\{x*100.0}%", "top:\{y*100.0}%"]
}

///|
/// Where a box lies on its picture, from its top left, all in fractions.
fn area(
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) -> Array[String] {
  [..position(x, y), "width:\{width*100.0}%", "height:\{height*100.0}%"]
}

///|
/// A kept note on its version's picture, numbered (ADR 0009).
fn pin(
  note : @review.Annotation,
  number : String,
  selected~ : Bool = false,
) -> @h.Html {
  marker(
    note.x,
    note.y,
    note.width,
    note.height,
    number,
    title=note.text,
    selected~,
  )
}

///|
/// A note drawn on its picture, numbered: a pin at its point, or its box
/// with the pin at the box's top left.
fn marker(
  x : Double,
  y : Double,
  width : Double,
  height : Double,
  number : String,
  title? : String,
  selected~ : Bool = false,
) -> @h.Html {
  if width == 0.0 {
    return @h.span(
      class="pin" + active(selected),
      style=position(x, y),
      title?,
      number,
    )
  }
  @h.span(
    class="box" + active(selected),
    style=area(x, y, width, height),
    title?,
    [@h.span(class="pin", number)],
  )
}

///|
fn plate(
  v : @review.Version,
  draft : Draft?,
  send : @cmd.Emit[Msg],
  current : Bool,
  selected~ : Int32 = 0,
) -> @h.Html {
  let pins = []
  for i, note in v.annotations {
    pins.push(pin(note, (i + 1).to_string(), selected=note.id == selected))
  }
  if draft is Some(d) {
    pins.push(
      @h.span(class="pin draft", style=position(d.x, d.y), [
        icon("M5 12H19 M12 5V19"),
      ]),
    )
  }
  let attrs = @h.Attrs::build()
  if current {
    attrs.on_click(e => send(Mark(fraction(e, true), fraction(e, false))))
    |> ignore
  }
  @h.div(class="plate", [
    @h.div(class="paper" + active(current), attrs~, [image(v), ..pins]),
    @h.small(
      class=if v.eligibility == "" { "" } else { "ineligible" },
      "v\{v.revision} · \{origin(v)}",
    ),
  ])
}

///|
fn panel(s : Model, v : @review.Version, send : @cmd.Emit[Msg]) -> @h.Html {
  let notes = []
  for i, n in v.annotations {
    notes.push(
      @h.div(
        id="note-\{n.id}",
        class="note" + active(s.selected == n.id),
        attrs=@h.Attrs::build().tabindex(-1),
        [
          @h.b((i + 1).to_string()),
          @h.div([@h.span(n.text), receipt(n, v.reason, send)]),
        ],
      ),
    )
  }
  let editor = if s.draft is Some(d) {
    @h.form(
      class="editor",
      on_submit=send(Save(Pin(v.id, d.x, d.y, d.text, d.token))),
      [
        @h.input(
          value=d.text,
          maxlength=500,
          placeholder="在此处添加标注",
          on_input=send.map(t => Text(t)),
        ),
        @h.div(class="line", [
          @h.button(
            type_="button",
            class="cancel",
            on_click=send(Cancel),
            "取消",
          ),
          @h.button(
            type_="submit",
            class="submit",
            disabled=s.saving || d.text.trim() == "",
            "保存标注",
          ),
        ]),
      ],
    )
  } else {
    @h.button(class="add", on_click=send(Mark(0.5, 0.5)), "＋ 添加标注")
  }
  @h.section(
    [
      @h.div(class="line", [
        @h.strong("标注 · \{notes.length()}"),
        @h.button(class="refresh", on_click=send(Refresh), "刷新"),
      ]),
      ..notes,
      @h.p(
        class="receipt destination",
        if v.checkout == "" {
          "保存到本地 · \{v.reason}"
        } else {
          "Factorium · \{v.checkout}"
        },
      ),
      editor,
    ],
  )
}
