///|
/// A decision the owner made on one subject, waiting for the passkey, as
/// `GET /pending` answers it: `stale` says why it can be signed no more, or
/// "". It is never a verdict.
#derive(Eq)
priv struct Waiting {
  id : Int32
  subject : Json
  name : String
  decision : String
  covers : Json
  sha256 : String
  stale : String
}

///|
/// The pending decisions `body` answers, oldest first; none when it is not
/// that answer.
fn waiting_of(body : String) -> Array[Waiting]? {
  guard (@json.parse(body) catch { _ => Json::null() }) is Object(o) &&
    o.get("pending") is Some(Array(rows)) else {
    return None
  }
  let text = (o : Map[String, Json], key : String) => {
    match o.get(key) {
      Some(String(s)) => s
      _ => ""
    }
  }
  Some(
    rows.filter_map(row => {
      guard row is Object(o) && o.get("id") is Some(Number(id, ..)) else {
        return None
      }
      Some({
        id: id.to_int(),
        subject: o.get("subject").unwrap_or(Json::null()),
        name: text(o, "name"),
        decision: text(o, "decision"),
        covers: o.get("covers").unwrap_or(Json::null()),
        sha256: text(o, "sha256"),
        stale: text(o, "stale"),
      })
    }),
  )
}

///|
/// The pending decision on `subject`, if one waits.
fn waiting_on(s : Model, subject : Json) -> Waiting? {
  s.pending.iter().find_first(w => w.subject == subject)
}

///|
/// What the press asks to sign: each pending decision the page lists, as
/// `{"id", "sha256"}`, and nothing else (ADR 0005). The server signs those
/// that still stand, and names the rest, the stale ones shown among them.
fn listed_members(s : Model) -> String {
  let members = s.pending.map(w => ({ "id": w.id, "sha256": w.sha256 } : Json))
  ({ "members": Json::array(members) } : Json).stringify()
}

///|
/// Posts `body` as the owner to `path`: "" once accepted, else why not.
extern "js" fn owner_post(path : String, body : String) -> @js.Promise[String] =
  #| (path, body) => fetch(path, {method:'POST', body,
  #|   headers:{'Content-Type':'application/json','X-Moonlight':'owner'}})
  #|   .then(async r => r.ok ? '' : ((await r.json().catch(()=>({}))).error || `${path} 没有应答（HTTP ${r.status}）`))
  #|   .catch(() => '本地服务没有应答')

///|
/// The owner's decision, `approve` or `reopen`, on the subject `target`
/// names, kept pending: no passkey prompt rises for it.
fn pend(target : String, decision : String, send : @cmd.Emit[Msg]) -> @cmd.Cmd {
  @cmd.perform(why => send(Decided(why)), () => {
    owner_post("/pending", proposal(target, decision)).wait() catch {
      _ => "本地服务没有应答"
    }
  })
}

///|
/// Takes the pending decision `id` out: nothing of it is signed.
fn unpend(id : Int32, send : @cmd.Emit[Msg]) -> @cmd.Cmd {
  @cmd.perform(why => send(Decided(why)), () => {
    owner_post("/pending/remove", ({ "id": id } : Json).stringify()).wait() catch {
      _ => "本地服务没有应答"
    }
  })
}

///|
/// What the owner decided, in words.
fn decided_label(decision : String) -> String {
  if decision == "reopen" {
    "撤回认可"
  } else {
    "认可"
  }
}

///|
/// One pending decision as the list shows it: its picture, or a flow's
/// steps; what was decided, on what; why it is stale; and taking it out.
fn waiting_item(s : Model, w : Waiting, send : @cmd.Emit[Msg]) -> @h.Html {
  let picture = match w.covers {
    Object(o) if o.get("digest") is Some(String(digest)) &&
      o.get("version") is Some(Number(version, ..)) =>
      @h.button(
        class="mount",
        title="打开查看",
        on_click=send(Open(version.to_int())),
        [
          @h.img(
            attrs=@h.Attrs::build().loading("lazy"),
            src="/thumb/" + digest,
            alt=w.name,
          ),
        ],
      )
    _ => {
      let steps = s.flows
        .iter()
        .find_first(f => f.subject() == w.subject)
        .map(f => f.steps.map(step => step.name))
        .unwrap_or([])
      @h.div(class="mount flow", [
        @h.small("流程"),
        @h.ol(steps.map(step => @h.li(step))),
      ])
    }
  }
  @h.li(class="waiting" + (if w.stale == "" { "" } else { " stale" }), [
    picture,
    @h.div(class="what", [
      @h.strong(decided_label(w.decision)),
      @h.span(w.name),
      if w.stale == "" {
        @h.fragment([])
      } else {
        @h.p("已过时，不会签名：\{w.stale}")
      },
    ]),
    @h.button(
      class="take",
      title="取出，不签",
      on_click=send(Unpend(w.id)),
      disabled=s.signing,
      "取出",
    ),
  ])
}

///|
/// 待签名: every decision waiting for the passkey, in plain view, and the
/// one press that signs exactly those listed that still stand (ADR 0005).
fn signing_page(s : Model, send : @cmd.Emit[Msg]) -> @h.Html {
  let fresh = s.pending.filter(w => w.stale == "").length()
  let stale = s.pending.length() - fresh
  @h.section(class="signing", [
    @h.h2("待签名"),
    @h.p(
      "每一项都是你逐个打开后作的决定。按一次通行密钥，签下面列出的每一项，列表之外的都不签；签名之前，它们都不算认可。不是你作的决定，请取出。",
    ),
    if s.pending.is_empty() {
      @h.div(
        class="empty",
        "没有待签名的决定。打开截图或流程，点 ✓ 决定后，它会列在这里。",
      )
    } else {
      @h.ol(class="queue", s.pending.map(w => waiting_item(s, w, send)))
    },
    if s.pressed == "" {
      @h.fragment([])
    } else {
      @h.p(class="outcome", s.pressed)
    },
    @h.div(class="seal", [
      @h.span(
        "将签名 \{fresh} 项" +
        (if stale == 0 { "" } else { "；\{stale} 项已过时，不签" }),
      ),
      @h.button(
        class="press",
        on_click=send(Seal),
        disabled=fresh == 0 || s.signing,
        if s.signing {
          "等待通行密钥…"
        } else {
          "用通行密钥签名 \{fresh} 项"
        },
      ),
    ]),
  ])
}
