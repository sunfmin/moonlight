///|
extern "js" fn dialog(id : Int32) -> Unit =
  #| id => {
  #|   const d=document.querySelector('.details')
  #|   if(id) {
  #|     d.returnTo=document.activeElement
  #|     d.onkeydown=e=>{
  #|       if(e.key==='Tab'){e.preventDefault();d.querySelector('.close').focus()}
  #|     }
  #|     d.showModal()
  #|     d.scrollTop=0
  #|   } else {
  #|     d.close()
  #|     const trigger=d.returnTo?.isConnected?d.returnTo:document.querySelector('.ticket,.feedback,.back')
  #|     trigger?.focus({preventScroll:true})
  #|   }
  #| }

///|
fn details(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  let content = []
  if s.details > 0 && find_note(s, s.details) is Some(note) && note.issue > 0 {
    let notes = []
    let timeline : Array[@review.Event] = []
    let mut project = ""
    for v in s.versions {
      for i, n in v.annotations {
        if n.checkout != note.checkout || n.issue != note.issue {
          continue
        }
        project = v.project
        notes.push(
          @h.article([
            @h.small("\{v.screen}　v\{v.revision}　标注 \{i+1}"),
            @h.div(n.text),
            if n.response != "" {
              @h.p(class="response", "回复　" + n.response)
            } else {
              @h.small("待回复")
            },
          ]),
        )
        for e in n.events {
          if e.state
            is ("pending" | "created" | "appended" | "failed" | "handled") {
            timeline.push({
              ..e,
              detail: "\{v.screen} v\{v.revision} · \{i+1}　" + e.detail,
            })
          } else if !timeline.contains(e) {
            timeline.push(e)
          }
        }
      }
    }
    timeline.sort_by((a, b) => a.at.compare(b.at))
    content.push(
      @h.div(class="line", [
        @h.strong(link(note)),
        @h.button(class="close", on_click=send(Details(0)), "关闭"),
      ]),
    )
    content.push(@h.h2(project + " · " + @review.review_title))
    content.push(
      @h.p(
        "查看每条标注所在版本的原图和位置，对照当前画面核实问题。按需调整并验证，逐条回复处理结果。",
      ),
    )
    content.push(@h.h3("相关标注"))
    content.push(@h.fragment(notes))
    content.push(@h.h3("处理记录"))
    for e in timeline {
      content.push(
        @h.div(class="event", [
          @h.time(title=e.at, stamp(e.at)),
          @h.div([@h.strong(label(e.state)), @h.small(e.detail)]),
        ]),
      )
    }
  }
  @h.dialog(
    class="details",
    attrs=@h.Attrs::build().aria_label("工单详情"),
    on_cancel=send(Details(0)),
    content,
  )
}
