///|
extern "js" fn minute() -> Int32 =
  #| () => Math.floor(Date.now()/60000)

///|
extern "js" fn relative(iso : String) -> String =
  #| iso => {
  #|   if(!iso)return '时间未知'
  #|   const m=Math.floor((Date.now()-Date.parse(iso))/60000)
  #|   return m<1?'刚刚':m<60?m+' 分钟前':m<1440?Math.floor(m/60)+' 小时前':Math.floor(m/1440)+' 天前'
  #| }

///|
extern "js" fn locate(id : Int32) -> Unit =
  #| id => {
  #|   const note=document.getElementById('note-'+id)
  #|   note?.focus({preventScroll:true})
  #|   note?.scrollIntoView({block:'center'})
  #| }

///|
fn label(state : String) -> String {
  match state {
    "local" => "仅本地"
    "pending" => "待投递"
    "failed" => "投递失败"
    "created" => "已创建工单"
    "appended" => "已追加到工单"
    "working" | "in_progress" => "处理中"
    "landing" => "正在合并"
    "handled" => "已回复"
    "ready" => "等待处理"
    "waiting_for_human" => "等待确认"
    "parked" => "已暂停"
    "closed" => "工单已关闭"
    _ => "已投递"
  }
}

///|
fn link(n : @review.Annotation) -> String {
  "\{n.checkout} #\{n.issue}"
}

///|
fn receipt(
  n : @review.Annotation,
  reason : String,
  send : @cmd.Emit[Msg],
) -> @h.Html {
  let items = [
    @h.span(
      class="state",
      if n.progress == "closed" && n.response == "" {
        "已关闭，待回复"
      } else {
        label(n.status)
      },
    ),
    @h.time(title=n.saved, relative(n.saved)),
  ]
  if n.issue > 0 {
    items.push(@h.button(class="ticket", on_click=send(Details(n.id)), link(n)))
  } else if n.checkout != "" && n.status is ("local" | "failed") {
    items.push(
      @h.button(
        class="retry",
        on_click=send(Save(Send(n.id, n.attempt))),
        if n.status == "failed" {
          "重试"
        } else {
          "发送"
        },
      ),
    )
  }
  @h.div([
    @h.div(class="receipt", items),
    if n.response != "" {
      @h.p(class="response", n.response)
    } else if n.status == "local" && n.checkout == "" {
      @h.p(class="receipt", reason)
    } else if n.failure != "" {
      @h.p(class="failure", n.failure)
    } else {
      @h.fragment([])
    },
  ])
}

///|
fn category(n : @review.Annotation) -> String {
  match n.status {
    "in_progress" => "处理中"
    "handled" => "已完成"
    "failed" => "投递失败"
    _ => "待处理"
  }
}

///|
let filters : Array[String] = [
  "全部", "待处理", "处理中", "已完成", "投递失败",
]

///|
fn inbox(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  let entries : Array[(Int32, @h.Html)] = []
  for v in s.versions {
    for i, n in v.annotations {
      if s.filter != filters[0] && category(n) != s.filter {
        continue
      }
      if !s.only.is_empty() && !s.only.contains(n.id) {
        continue
      }
      let open = send(Locate(v.id, n.id))
      entries.push(
        (
          n.id,
          @h.article(class="feedback-row", [
            @h.button(class="original", on_click=open, [
              @h.span(class="marked", [
                @h.span([image(v), pin(n, (i + 1).to_string())]),
              ]),
              @h.div([
                @h.strong(v.project),
                @h.small("\{v.screen}　v\{v.revision}　标注 \{i+1}"),
                @h.span(n.text),
              ]),
            ]),
            receipt(n, v.reason, send),
          ]),
        ),
      )
    }
  }
  entries.sort_by((a, b) => b.0.compare(a.0))
  @h.div(class="inbox", [
    @h.h1("反馈"),
    @h.div(
      class="filters",
      filters.map(f => {
        @h.button(
          class=active(s.filter == f),
          on_click=send(Filter(f)),
          attrs=@h.Attrs::build().aria_pressed((s.filter == f).to_string()),
          f,
        )
      }),
    ),
    if s.only.is_empty() {
      @h.fragment([])
    } else {
      @h.div(class="only line", [
        @h.span("现场发送的 \{s.only.length()} 条"),
        @h.button(
          class="all",
          on_click=send(Navigate(Feedback)),
          "看全部反馈",
        ),
      ])
    },
    if entries.is_empty() {
      @h.p("暂无反馈")
    } else {
      @h.fragment(entries.map(e => e.1))
    },
    talks(s, send),
    owner_panel(s, send),
  ])
}

///|
/// The enrolled owner's public key, shown to the owner to pin in a consumer
/// that checks verdicts itself, from their own screen.
fn owner_panel(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  guard s.owner is Some(owner) else {
    return @h.section(class="owner", [
      @h.h2("主人"),
      @h.p("尚未登记主人：第一次认可时用通行密钥登记。"),
    ])
  }
  @h.section(class="owner", [
    @h.h2("主人公钥"),
    @h.p(
      "要自己核验认可的项目，钉住这把公钥（base64 DER SubjectPublicKeyInfo）。",
    ),
    @h.code(class="public-key", owner.public_key),
    @h.div(class="receipt", [
      @h.button(
        class="copy",
        on_click=send(Copy(owner.public_key)),
        if s.copied {
          "已复制"
        } else {
          "复制公钥"
        },
      ),
      @h.small("SHA-256 \{owner.key}"),
    ]),
  ])
}

///|
/// Puts `text` on the clipboard; rejects when it does not take.
extern "js" fn copy(text : String) -> @js.Promise[Bool] =
  #| text => navigator.clipboard.writeText(text).then(() => true)

///|
fn find_note(s : Model, id : Int32) -> @review.Annotation? {
  for v in s.versions {
    for n in v.annotations {
      if n.id == id {
        return Some(n)
      }
    }
  }
  None
}

///|
/// Only an accepted POST from this tab contributes an ID. Reads can resolve
/// it once, without replay on reload, and each receipt gets its own timer.
fn notify(s : Model, send : @cmd.Emit[Msg]) -> (Model, @cmd.Cmd) {
  let waiting = []
  let mut toast = s.toast
  for id in s.waiting {
    if find_note(s, id) is Some(n) {
      if n.failure != "" {
        continue
      }
      if n.issue > 0 && toast == 0 && s.details == 0 && s.draft is None {
        toast = id
        continue
      }
    }
    waiting.push(id)
  }
  (
    { ..s, waiting, toast, },
    if toast != s.toast {
      @cmd.delay(send(Dismiss(toast)), 3000)
    } else {
      @cmd.none
    },
  )
}

///|
fn toast(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  guard s.toast > 0 && find_note(s, s.toast) is Some(n) else {
    return @h.fragment([])
  }
  @h.div(class="toast", attrs=@h.Attrs::build().role("status"), [
    @h.span(label(n.action) + " " + link(n)),
    @h.button(on_click=send(Details(n.id)), "查看详情"),
  ])
}

///|
/// «讨论»: every discussion, newest first, each opening its version with
/// its timeline. A discussion is never delivered (ADR 0010).
fn talks(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  let rows : Array[(String, @h.Html)] = []
  for v in s.versions {
    for d in v.discussions {
      let last = match d.entries.last() {
        Some(e) => "\{entry_kind(e.kind)}：\{e.text}"
        None => "代理还没有记录"
      }
      let marks = d.marks.map(m => {
        marker(m.x, m.y, m.width, m.height, "#\{d.id}", kind=" discussion")
      })
      rows.push(
        (
          d.at,
          @h.article(class="feedback-row talk", [
            @h.button(class="original", on_click=send(Discussed(v.id, d.id)), [
              @h.span(class="marked", [@h.span([image(v), ..marks])]),
              @h.div([
                @h.strong(v.project),
                @h.small(
                  "\{v.screen}　版本 \{v.id}　讨论 #\{d.id} · \{d.entries.length()} 条记录",
                ),
                @h.span(last),
              ]),
            ]),
            @h.time(title=d.at, relative(d.at)),
          ]),
        ),
      )
    }
  }
  // A live filing's notes are shown alone.
  guard !rows.is_empty() && s.only.is_empty() else { return @h.fragment([]) }
  rows.sort_by((a, b) => b.0.compare(a.0))
  @h.section(class="talks", [@h.h2("讨论"), ..rows.map(r => r.1)])
}
