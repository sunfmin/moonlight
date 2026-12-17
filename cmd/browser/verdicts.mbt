///|
/// Reads the server's answer at `path`, or "" when it gives none: `/owner`,
/// who the owner is; `/flows`, every project's flows, each with where it
/// stands; `/pending`, the decisions waiting for the passkey. It never
/// rejects: several are read at once, and one refused (a server restarting)
/// while another is awaited would be an unhandled rejection.
extern "js" fn read(path : String) -> @js.Promise[String] =
  #| path => fetch(path,{signal:AbortSignal.timeout(8000)}).then(r=>r.ok?r.text():'').catch(()=>'')

///|
/// The owner's passkey ceremony, all of it in the browser that holds the
/// passkey: enroll it the first time, then have the server propose a
/// statement at `propose`, sign it, and submit the assertion with the
/// proposal to `submit`. Answers "" once accepted, or for a group what it
/// signed and what it left out as stale; else why not: the
/// server's refusal, or for a route that does not answer (404 or 5xx with no
/// refusal) the route and its status. The relying party is localhost, the one host
/// the server opens a page on (ADR 0017).
extern "js" fn ceremony(
  propose : String,
  submit : String,
  body : String,
) -> @js.Promise[String] =
  #| async (propose, submit, body) => {
  #|   if (!window.PublicKeyCredential) return '此浏览器不支持通行密钥'
  #|   const b64 = buf => btoa(String.fromCharCode(...new Uint8Array(buf)))
  #|   const bytes = s => Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/').padEnd(Math.ceil(s.length/4)*4,'=')), c => c.charCodeAt(0))
  #|   const url = buf => b64(buf).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'')
  #|   const call = (path, body) => fetch(path, {method:'POST', body:JSON.stringify(body),
  #|     headers:{'Content-Type':'application/json','X-Moonlight':'owner'}})
  #|     .then(async r => ({ok:r.ok, status:r.status, path, body:await r.json().catch(()=>({}))}))
  #|   const why = (r, refused) => r.body.error ||
  #|     (r.status === 404 || r.status >= 500 ? `${r.path} 没有应答（HTTP ${r.status}）` : refused)
  #|   try {
  #|     const state = await fetch('/owner').then(r => r.json())
  #|     if (!state.owner) {
  #|       const made = await navigator.credentials.create({publicKey:{
  #|         challenge:bytes(state.challenge), rp:{id:state.rp, name:'Moonlight'},
  #|         user:{id:crypto.getRandomValues(new Uint8Array(16)), name:'owner', displayName:'Moonlight 主人'},
  #|         pubKeyCredParams:[{type:'public-key', alg:-7}], attestation:'none',
  #|         authenticatorSelection:{userVerification:'required', residentKey:'preferred'}}})
  #|       const enrolled = await call('/owner', {credential:url(made.rawId),
  #|         key:b64(made.response.getPublicKey()), client:b64(made.response.clientDataJSON),
  #|         authenticator:b64(made.response.getAuthenticatorData())})
  #|       if (!enrolled.ok) return why(enrolled, '登记失败')
  #|     }
  #|     const sent = JSON.parse(body)
  #|     const asked = await call(propose, sent)
  #|     if (!asked.ok) return why(asked, '主人验证失败')
  #|     // A group signs only what the page listed: never more (ADR 0005).
  #|     if (sent.members) {
  #|       const group = JSON.parse(asked.body.statement)
  #|       const listed = new Set(sent.members.map(m => m.sha256))
  #|       if (!Array.isArray(group.members) || !group.members.every(h => listed.has(h)))
  #|         return '要签的内容与列表不符，没有签名'
  #|     }
  #|     const got = await navigator.credentials.get({publicKey:{challenge:bytes(asked.body.challenge),
  #|       rpId:'localhost', userVerification:'required',
  #|       allowCredentials:[{type:'public-key', id:bytes(asked.body.credential)}]}})
  #|     const done = await call(submit, {...asked.body,
  #|       authenticator:b64(got.response.authenticatorData), client:b64(got.response.clientDataJSON),
  #|       signature:b64(got.response.signature)})
  #|     if (!done.ok) return why(done, '主人验证失败')
  #|     // A group answers what it signed, and names what it left out.
  #|     if (done.body.signed === undefined) return ''
  #|     const stale = [...(asked.body.stale || []), ...(done.body.stale || [])]
  #|     return `已签名 ${done.body.signed} 项，现在是主人的认可` + (stale.length ? '；已过时，没有签：' +
  #|       stale.map(x => `${x.name}（${x.reason}）`).join('；') : '')
  #|   } catch (e) {
  #|     return e && e.name === 'NotAllowedError' ? '已取消' : '通行密钥不可用'
  #|   }
  #| }

///|
/// What the server proposes for the owner to sign about `subject`, a
/// target's JSON: `decision` on it.
fn proposal(subject : String, decision : String) -> String {
  let parsed = @json.parse(subject) catch { _ => Json::null() }
  guard parsed is Object(o) else { return subject }
  let body = o.copy()
  body["decision"] = Json::string(decision)
  Json::object(body).stringify()
}

///|
/// What the owner can ask about a subject: `{"version": id}` or a flow.
fn target(subject : Json, id : Int32) -> String {
  match subject {
    Object(o) if o.get("kind") == Some("flow") =>
      (
        { "project": o.get("project").unwrap(), "flow": o.get("flow").unwrap() } :
        Json).stringify()
    _ => ({ "version": id } : Json).stringify()
  }
}

///|
/// The owner's action on a subject where it stands: decide to approve it as
/// it is now, or to withdraw an approval that still covers it, either kept
/// pending until the press under 待签名; or take a pending decision out.
fn verdict_tool(
  s : Model,
  standing : @review.Standing,
  subject : Json,
  id : Int32,
  send : @cmd.Emit[Msg],
  eligible~ : Bool = true,
) -> @h.Html {
  let approved = standing is Approved(_)
  // A version that cannot stand for its target is history: nothing to sign.
  let closed = !eligible || standing is Superseded(_)
  let decide = if approved { "reopen" } else { "approve" }
  let (class, label, action, disabled) = match
    (standing, waiting_on(s, subject)) {
    (Pending(_), waiting) =>
      (
        " pending",
        "取出待签的决定",
        waiting.map(w => send(Unpend(w.id))).unwrap_or(@cmd.none),
        waiting is None,
      )
    _ =>
      (
        active(approved),
        if approved {
          "撤回认可"
        } else {
          "认可"
        },
        send(Decide(target(subject, id), decide)),
        closed && !approved,
      )
  }
  tool(
    "approve" + class,
    label,
    "M4 12L10 18L20 6",
    action,
    disabled=s.signing || disabled,
  )
}

///|
/// Where a subject stands, in words: the scope, the reason and what to do.
fn verdict_note(
  standing : @review.Standing,
  scope : String,
  send : @cmd.Emit[Msg],
  legacy~ : Bool = false,
) -> @h.Html {
  let (class, text) = match standing {
    Approved(at) => ("approved", "主人已认可 · \{stamp(at)}")
    Reopened(why) =>
      (
        "reopened",
        "需要重新认可：\{why}。范围：\{scope}。核对后点 ✓ 认可。",
      )
    Requested(note) =>
      (
        "requested",
        "代理请求认可" +
        (if note == "" { "" } else { "：" + note }) +
        "。只有主人能认可。",
      )
    Pending(decision) =>
      (
        "pending",
        "已决定\{decided_label(decision)}，等待通行密钥：签名前不算认可。",
      )
    Superseded(why) => ("superseded", why)
    Open if legacy =>
      ("legacy", "旧版认可记录，没有主人签名，不算认可。")
    Open => ("open", "尚未认可")
  }
  if standing is Pending(_) {
    // The way to the press, from where the owner decided.
    @h.p(class="verdict pending", [
      @h.span(text),
      @h.button(
        class="go",
        on_click=send(Navigate(Signing)),
        "去待签名 →",
      ),
    ])
  } else {
    @h.p(class="verdict " + class, text)
  }
}

///|
/// A version's scope: its screen, and the scenario and variant it shows.
fn scope(v : @review.Version) -> String {
  [v.screen, v.scenario, v.variant].filter(p => p != "").join(" · ")
}

///|
/// The project's flows from its trot-cli ledger, each with its steps and its
/// owner's verdict on the behaviour they show.
fn flows(s : Model, project : String, send : @cmd.Emit[Msg]) -> @h.Html {
  let mine = s.flows.filter(f => f.project == project)
  if mine.is_empty() {
    return @h.fragment([])
  }
  @h.section(
    class="flows",
    [
      @h.h2("流程"),
      ..mine.map(f => {
        @h.article(class="flow", [
          @h.div(class="line", [
            @h.strong(f.title),
            verdict_tool(s, f.standing, f.subject(), 0, send),
          ]),
          @h.ol(
            f.steps.map(step => {
              @h.li([
                @h.span(step.name),
                @h.small(
                  [step.screen, step.state].filter(p => p != "").join(" · "),
                ),
              ])
            }),
          ),
          verdict_note(f.standing, "流程 \{f.title}", send),
        ])
      }),
    ],
  )
}
