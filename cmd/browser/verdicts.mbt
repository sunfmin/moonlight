///|
/// Reads the owner's verdicts and the agents' requests.
extern "js" fn read_verdicts() -> @js.Promise[String] =
  #| () => fetch('/verdicts',{signal:AbortSignal.timeout(8000)}).then(r=>r.ok?r.text():'')

///|
/// Reads the flows of every project's trot-cli ledger.
extern "js" fn read_flows() -> @js.Promise[String] =
  #| () => fetch('/flows',{signal:AbortSignal.timeout(8000)}).then(r=>r.ok?r.text():'')

///|
/// The owner's passkey ceremony, all of it in the browser that holds the
/// passkey: enroll it the first time, then have the server propose a
/// statement at `propose`, sign it, and submit the assertion with the
/// proposal to `submit`. Answers "" once accepted, else why not. The relying
/// party is localhost, so a page on 127.0.0.1 moves there first.
extern "js" fn ceremony(
  propose : String,
  submit : String,
  body : String,
) -> @js.Promise[String] =
  #| async (propose, submit, body) => {
  #|   if (location.hostname !== 'localhost') {
  #|     location.replace(location.href.replace(location.hostname, 'localhost'))
  #|     return '正在切换到 localhost'
  #|   }
  #|   if (!window.PublicKeyCredential) return '此浏览器不支持通行密钥'
  #|   const b64 = buf => btoa(String.fromCharCode(...new Uint8Array(buf)))
  #|   const bytes = s => Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/').padEnd(Math.ceil(s.length/4)*4,'=')), c => c.charCodeAt(0))
  #|   const url = buf => b64(buf).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'')
  #|   const call = (path, body) => fetch(path, {method:'POST', body:JSON.stringify(body),
  #|     headers:{'Content-Type':'application/json','X-Moonlight':'owner'}})
  #|     .then(async r => ({ok:r.ok, body:await r.json().catch(()=>({}))}))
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
  #|       if (!enrolled.ok) return enrolled.body.error || '登记失败'
  #|     }
  #|     const asked = await call(propose, JSON.parse(body))
  #|     if (!asked.ok) return asked.body.error || '主人验证失败'
  #|     const got = await navigator.credentials.get({publicKey:{challenge:bytes(asked.body.challenge),
  #|       rpId:'localhost', userVerification:'required',
  #|       allowCredentials:[{type:'public-key', id:bytes(asked.body.credential)}]}})
  #|     const done = await call(submit, {...asked.body,
  #|       authenticator:b64(got.response.authenticatorData), client:b64(got.response.clientDataJSON),
  #|       signature:b64(got.response.signature)})
  #|     return done.ok ? '' : (done.body.error || '主人验证失败')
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
/// The owner's action on a subject: approve it as it is now, or withdraw an
/// approval that still covers it.
fn verdict_tool(
  s : Model,
  subject : Json,
  id : Int32,
  send : @cmd.Emit[Msg],
  eligible~ : Bool = true,
) -> @h.Html {
  let standing = @review.standing(subject, id, s.verdicts, s.requests)
  let approved = standing is Approved(_)
  // A version that cannot stand for its target is history: nothing to sign.
  let closed = !eligible || standing is Superseded(_)
  tool(
    "approve" + active(approved),
    if approved {
      "撤回认可"
    } else {
      "认可"
    },
    "M4 12L10 18L20 6",
    send(
      Decide(target(subject, id), if approved { "reopen" } else { "approve" }),
    ),
    disabled=s.signing || (closed && !approved),
  )
}

///|
/// Where a subject stands, in words: the scope, the reason and what to do.
fn verdict_note(
  s : Model,
  subject : Json,
  id : Int32,
  scope : String,
  legacy~ : Bool = false,
) -> @h.Html {
  let (class, text) = match
    @review.standing(subject, id, s.verdicts, s.requests) {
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
    Superseded(why) => ("superseded", why)
    Open if legacy =>
      ("legacy", "旧版认可记录，没有主人签名，不算认可。")
    Open => ("open", "尚未认可")
  }
  @h.p(class="verdict " + class, text)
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
            verdict_tool(s, f.subject(), 0, send, eligible=f.superseded == ""),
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
          if f.superseded == "" {
            verdict_note(s, f.subject(), 0, "流程 \{f.title}")
          } else {
            @h.p(class="verdict superseded", f.superseded)
          },
        ])
      }),
    ],
  )
}
