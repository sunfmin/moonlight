// The owner's verdicts in the packaged browser: a passkey held by Chromium's
// virtual authenticator stands in for the owner's device, and an agent's
// browser holds a key of its own. No credential is stored anywhere.
import {execFile} from 'node:child_process'
import {promisify} from 'node:util'
import {mkdirSync,writeFileSync} from 'node:fs'
import {join} from 'node:path'
import {profile} from 'moonlight-protocol/conformance/profile.mjs'
import assert from 'node:assert/strict'
import {REFERENCE_HOSTS} from 'moonlight-protocol/conformance/provider.mjs'
import {main,rendered,ingest,captured,pinTimes,registeredApp,sourceRoot,shooter,publish,passkey} from './fixture.mjs'

// A verdict's standing reaches the page by its poll of /library and /flows,
// whose every read checks each signature of its kind with openssl: on a loaded host (load 45 to 200,
// 2026-12-13) one read took 1 to 8 s, so a wait for it has 30 s, the rest
// the 10 s default.
const polled={timeout:30000}

await main(import.meta,async t=>{
  await rendered(t)
  await t.start()
  publish(await owner(t))
  await paced(t)
})

// On a slow host the page keeps one read of each kind in flight: its next
// poll waits for the last one's answers. A poll on a fixed beat piled
// reads up on a server slower than the beat until each outlived its
// timeout, and the page never saw a verdict made meanwhile.
async function paced(t) {
  const page=await t.browser.newPage()
  const flight={},most={}
  await page.route(u=>['/library','/owner','/flows'].includes(u.pathname),async route=>{
    const path=new URL(route.request().url()).pathname
    flight[path]=(flight[path]??0)+1
    most[path]=Math.max(most[path]??0,flight[path])
    await new Promise(r=>setTimeout(r,1500))
    flight[path]--
    await route.continue().catch(()=>{})
  })
  await page.goto(t.url)
  await page.waitForTimeout(6000)
  await page.close()
  assert.deepEqual(most,{'/library':1,'/owner':1,'/flows':1})
  console.log('Owner poll paced to a slow server passed')
}

// A project whose source repository holds one flow of a trot-cli ledger,
// bound to the iPhone and last replayed, green, on one.
function ledger(t) {
  const root=join(t.cwd,'atlas-repo')
  mkdirSync(join(root,'qa/flows/save'),{recursive:true})
  mkdirSync(join(root,'e2e'),{recursive:true})
  const flow={kind:'trot-cli.flow',version:1,name:'save',title:'Save a trail',description:'Edit a trail and keep it',
    engine:'scene',script:'e2e/save.spec.ts',steps:[
      {name:'Edit the trail',description:'Type a new name',screen:'editor',state:'draft'},
      {name:'Save',description:'The trail is kept',screen:'editor',state:'saved'}],
    target:{platform:'ios',deviceFamily:'iphone'}}
  writeFileSync(join(root,'qa/flows/save/flow.json'),JSON.stringify(flow))
  writeFileSync(join(root,'qa/flows/save/replay.json'),JSON.stringify({kind:'trot-cli.replay',version:1,
    commit:'ef817f8',verdict:'green',findings:[],pictures:[],target:flow.target,
    runtime:{platform:'ios',deviceFamily:'iphone',environment:'device',osVersion:'26.0'}}))
  const script=join(root,'e2e/save.spec.ts')
  writeFileSync(script,"await $('~save').click(); await expect($('~status')).toHaveText('Saved')\n")
  sourceRoot(t,'Atlas',root)
  return script
}

// Gives the submissions, verdicts and requests made here the fixed times
// the others have, and shows them, so the pictures stay the same run to run.
async function steady(t,page,ready) {
  pinTimes(t)
  await page.reload()
  await page.waitForSelector(ready,polled)
}

async function owner(t) {
  const {browser,url:local,cli,images}=t
  const script=ledger(t)
  const lake=()=>cli('feedback').versions.find(v=>v.project==='Atlas'&&v.screen==='Lake')
  const verdicts=()=>cli('verdicts')
  assert.equal(verdicts().owner,null)

  const manifest={}
  const page=await browser.newPage({viewport:{width:1280,height:844},timezoneId:'UTC',locale:'zh-CN',
    colorScheme:'light',reducedMotion:'reduce',deviceScaleFactor:1})
  page.setDefaultTimeout(10000)
  await passkey(page)
  await page.clock.setFixedTime(new Date('2026-01-15T17:00:00Z'))
  const capture=shooter(page,{images:manifest,touch:false,width:1280,appearance:'light'})

  // A link on 127.0.0.1 opens on localhost, the passkey's origin, where it
  // pointed.
  await page.goto(local.replace('localhost','127.0.0.1')+'/#page=project/Atlas')
  await page.waitForSelector('.flows .flow')
  assert.match(page.url(),/^http:\/\/localhost:\d+\/#page=project(\/|%2F)Atlas$/)
  await page.goto(local)
  await page.locator('.project').filter({hasText:'Atlas'}).first().click()
  await page.waitForSelector('.flows .flow')
  assert.match(await page.innerText('.flows'),/Edit the trail[\s\S]*editor · draft[\s\S]*Save[\s\S]*editor · saved/)
  await page.locator('.print').first().click()
  await page.waitForSelector('.verdict.open')
  // The owner decides: no passkey prompt, and a decision waiting for it is
  // no verdict. The press enrolls once and signs: two ceremonies.
  await page.click('.tools .approve')
  await page.waitForSelector('.notes .verdict.pending',polled)
  assert.deepEqual([verdicts().verdicts.length,verdicts().pending.length],[0,1])
  await seal(page)
  await page.waitForSelector('.verdict.approved',polled)
  const first=verdicts()
  assert.match(first.owner.key,/^[0-9a-f]{64}$/)
  assert.equal(first.verdicts.length,1)
  assert.deepEqual([first.verdicts[0].verified,first.verdicts[0].current,first.verdicts[0].subject.screen],[true,true,'Lake'])
  await steady(t,page,'.verdict.approved')
  await capture('studio','approved')

  // A forged, foreign or unsigned request records nothing. (An agent's own
  // passkey is refused in service/verdict_wbtest.mbt: Chromium leaves a
  // request for a credential no authenticator holds open, not refused.)
  const evidence=first.verdicts[0].evidence
  const post=(path,data,headers={})=>page.request.post(local+path,{data,headers:{'X-Moonlight':'owner',...headers}})
  const forged=await post('/verdict',{...evidence,statement:evidence.statement.replace('approve','reopen')})
  assert.equal(forged.status(),409)
  assert.match((await forged.json()).error,/签名与认可内容不符|已过时/)
  assert.equal((await post('/verdict/propose',{decision:'approve',version:lake().id},{Origin:'http://evil.test'})).status(),403)
  assert.equal((await page.request.post(local+'/verdict',{data:evidence})).status(),403)
  assert.equal((await post('/owner',{credential:'agent',key:'AA',client:'AA',authenticator:'AA'})).status(),409)
  assert.equal(verdicts().verdicts.length,1)

  // The flow is approved as the ledger holds it; an agent may only ask.
  await page.click('.back')
  await page.waitForSelector('.flows')
  await page.click('.flows .approve')
  await page.waitForSelector('.flows .verdict.pending',polled)
  await seal(page)
  await page.waitForSelector('.flows .verdict.approved',polled)
  const ridge=cli('feedback').versions.find(v=>v.project==='Atlas'&&v.screen==='Ridge')
  assert(cli('request','--version',String(ridge.id),'--note','Spacing adjusted').changed)
  await page.locator('.prints article').filter({hasText:'Ridge'}).locator('.print').click()
  await page.waitForSelector('.notes .verdict.requested',polled)
  assert.match(await page.innerText('.notes .verdict'),/代理请求认可：Spacing adjusted/)
  assert.equal(verdicts().verdicts.length,2)

  // Save now discards: the screen renders the same bytes, so the visual
  // approval stands, while the flow's changed outcome reopens it.
  ingest(t,'Atlas',{'Lake=same.json':captured(images[2])})
  writeFileSync(script,"await $('~save').click(); await expect($('~status')).toHaveText('Discarded')\n")
  const after=verdicts().verdicts
  assert.deepEqual(after.map(v=>[v.subject.kind,v.current,v.reason]),
    [['visual',true,''],['flow',false,'动作或预期结果变了']])
  await page.click('.back')
  await page.waitForSelector('.flows .verdict.reopened',polled)
  assert.match(await page.innerText('.flows .verdict'),/需要重新认可：动作或预期结果变了。范围：流程 Save a trail/)
  await steady(t,page,'.flows .verdict.reopened')
  await capture('gallery','flows')

  // The same pixels rendered by the old Mac host, kept before targets, or by
  // a Mac for the iPhone's target: each a version of its own, history, which
  // neither replaces the iPhone's approved version nor reopens it.
  const old=ingest(t,'Atlas',{'Lake=same.png':images[2]}).versions[0]
  const mac=ingest(t,'Atlas',{'Lake=same.json':captured(images[2],
    {runtime:{platform:'macos',deviceFamily:'mac',environment:'device',osVersion:'26.2'}})}).versions[0]
  const kept=cli('feedback').versions
  assert.deepEqual([old,mac].map(v=>kept.find(k=>k.id===v.id)).map(v=>[v.target,v.eligibility]),
    [['','unknown-provenance'],['ios/iphone','target-mismatch']])
  assert.deepEqual(verdicts().verdicts.map(v=>[v.subject.kind,v.current]),[['visual',true],['flow',false]])
  assert.equal((await post('/verdict/propose',{decision:'approve',version:old.id})).status(),409)
  assert.match((await (await post('/verdict/propose',{decision:'approve',version:mac.id})).json()).error,/不能用于认可/)
  const approved=verdicts().verdicts[0].covers.version
  await page.goto(`${local}/#page=project%2FAtlas&version=${approved}`)
  await page.waitForSelector('.notes .verdict.approved',polled)
  await page.locator('.against button').filter({hasText:'旧图'}).click()
  await page.waitForSelector('.pair')
  assert.match(await page.innerText('.canvas'),/旧图/)
  assert.match(await page.innerText('.notes .provenance'),/目标 iOS · iPhone　实际宿主 iOS 26.2 · iPhone 真机/)
  // The comparison is the tab's own: chosen again after the times are fixed.
  await steady(t,page,'.against button')
  await page.locator('.against button').filter({hasText:'旧图'}).click()
  await page.waitForSelector('.pair')
  await capture('studio','history')

  // New bytes for Lake reopen its visual approval, with the reason.
  const next=ingest(t,'Atlas',{'Lake=same.json':captured(images[0])}).versions[0]
  // The Mac's r in between, history, is passed over: the iPhone's new
  // version replaces the one approved.
  const covered=kept.find(v=>v.id===approved).revision
  assert.equal(verdicts().verdicts[0].reason,`新版本 r${next.revision} 取代了认可的 r${covered}`)
  await page.click('.back')
  const fresh=page.locator('.prints article').filter({hasText:'Lake'}).filter({hasText:`v${next.revision}`})
  await fresh.waitFor()
  await fresh.locator('.print').click()
  await page.waitForSelector('.notes .verdict.reopened',polled)
  assert.match(await page.innerText('.notes .verdict'),/需要重新认可：新版本 r\d+ 取代了认可的 r\d+。范围：Lake。/)
  await steady(t,page,'.notes .verdict.reopened')
  await capture('studio','reopened')
  console.log('Owner enrollment, visual and flow verdicts, requests, forgery and invalidation passed')

  // The owner reads the key to pin from their own screen, and copies it.
  await page.context().grantPermissions(['clipboard-read','clipboard-write'],{origin:local})
  await page.goto(local+'/#page=feedback')
  await page.waitForSelector('.owner .public-key')
  assert.equal(await page.innerText('.owner .public-key'),first.owner.public_key)
  await page.click('.owner .copy')
  await page.waitForSelector('.owner .copy:text-is("已复制")')
  assert.equal(await page.evaluate(()=>navigator.clipboard.readText()),first.owner.public_key)
  console.log('Owner public key shown and copied passed')
  await live(page,{url:local,cli,capture,images:manifest})
  console.log('Owner live session on the reference provider, capture and isolation passed')
  await fits(page,local)
  console.log('The whole frame in view for an iPhone, iPad and Mac scene passed')
  await page.setViewportSize({width:1280,height:844})
  await apps(t,page,manifest)
  console.log('Owner notes across two live apps, filed and copied together, passed')
  await strangers(t,page)
  // Last, so the projects and verdicts it adds leave the pictures above as
  // they were.
  await page.setViewportSize({width:1280,height:844})
  await group(t,page,capture)
  console.log('Owner decisions made one by one, signed by one press, passed')
  await page.close()
  return manifest
}

// Signs what waits under 待签名, as the owner does: one press, then back.
async function seal(page) {
  await page.click('.verdict.pending .go')
  await page.waitForSelector('.signing .queue')
  await page.click('.seal .press')
  await page.waitForSelector('.signing .empty',polled)
  await page.goBack()
}

// TodoTide's review asks for 45 subjects: the owner opens and decides each
// alone, then one press signs them all. What an agent slips into the list,
// and a subject that changed after its ✓, are in plain view before the
// press; the press signs neither.
async function group(t,page,capture) {
  const {url:local,cli,images}=t
  const shots={}
  for(let i=1;i<=46;i++)shots[`Step ${String(i).padStart(2,'0')}=s${i}.json`]=captured(images[i%3])
  const made=ingest(t,'Tide',shots).versions
  assert.equal(made.length,46)
  for(const v of made) {
    await page.goto(`${local}/#page=project%2FTide&version=${v.id}`)
    await page.waitForSelector('.notes .verdict.open',polled)
    await page.click('.tools .approve')
    await page.waitForSelector('.notes .verdict.pending',polled)
  }
  assert.match(await page.innerText('.notes .verdict'),/已决定认可，等待通行密钥：签名前不算认可/)
  await steady(t,page,'.notes .verdict.pending')
  await capture('studio','pending')
  const signed=()=>cli('verdicts').verdicts.filter(v=>v.subject.project==='Tide')
  assert.equal(signed().length,0)
  // The last one changes after its ✓; an agent writes a decision the owner
  // never made, as the store's routes let anyone on this host.
  const late=made[45]
  ingest(t,'Tide',{[`${late.screen}=late.json`]:captured(images[2])})
  const ridge=cli('feedback').versions.find(v=>v.project==='Atlas'&&v.screen==='Ridge')
  const slipped=await page.request.post(local+'/pending',{data:{decision:'approve',version:ridge.id},
    headers:{'X-Moonlight':'owner'}})
  assert.equal(slipped.status(),200)
  await page.click('.verdict.pending .go')
  await page.waitForSelector('.signing .waiting.stale',polled)
  await page.waitForFunction(()=>document.querySelectorAll('.signing .waiting').length===47,null,polled)
  assert.equal(await page.innerText('.seal .press'),'用通行密钥签名 46 项')
  assert.match(await page.innerText('.waiting.stale'),/Step 46[\s\S]*已过时，不会签名：新版本/)
  assert.match(await page.innerText('.signing .waiting:last-child'),/Atlas · Ridge/)
  await capture('signing','queue')
  // The owner takes out what they did not decide, in view at the list's end.
  await page.locator('.signing .waiting').filter({hasText:'Atlas · Ridge'}).locator('.take').click()
  await page.waitForFunction(()=>document.querySelectorAll('.signing .waiting').length===46,null,polled)
  assert.equal(await page.innerText('.seal .press'),'用通行密钥签名 45 项')
  await page.evaluate(()=>scrollTo(0,document.body.scrollHeight))
  await capture('signing','end')
  await page.click('.seal .press')
  await page.waitForSelector('.signing .outcome',polled)
  assert.match(await page.innerText('.signing .outcome'),/已签名 45 项，现在是主人的认可；已过时，没有签：Tide · Step 46 .*（新版本 r2 取代了认可的 r1）/)
  await page.waitForFunction(()=>document.querySelectorAll('.signing .waiting').length===1,null,polled)
  const verdicts=signed()
  assert.equal(verdicts.length,45)
  assert(verdicts.every(v=>v.verified&&v.current&&v.decision==='approve'))
  // One press: one assertion, over the group each verdict names.
  assert.equal(new Set(verdicts.map(v=>v.evidence.signature)).size,1)
  assert(verdicts.every(v=>v.evidence.group===verdicts[0].evidence.group))
  assert.equal(JSON.parse(verdicts[0].evidence.group).members.length,45)
  assert(!cli('verdicts').verdicts.some(v=>v.subject.screen==='Ridge'))
  await capture('signing','signed')
}

// The owner's live session: signed in with the passkey, it drives the
// reference provider's scene, captures a frame, and stays out of reach of
// an agent's session and token.
async function live(page,{url,cli,capture,images}) {
  await page.goto(url)
  await page.getByRole('button',{name:'现场',exact:true}).click()
  await page.click('.live .start')
  await page.waitForSelector('.screen img')
  const session=await page.evaluate(()=>JSON.parse(sessionStorage.getItem('moonlight-live')))
  assert.equal(session.role,'owner')
  const call=(path,body,token=session.token,id=session.id)=>page.evaluate(async ([path,body,token,id])=>{
    const r=await fetch(`/live/${id}/${path}`,body?{method:'POST',body,headers:{'X-Moonlight':'live','X-Moonlight-Live':token}}:{headers:{'X-Moonlight-Live':token}})
    return {status:r.status,json:await r.json().catch(()=>null)}
  },[path,body,token,id])

  // The picture's points, as the scene counts them, wherever it is fitted.
  const on=async(x,y)=>{
    const b=await page.locator('.screen').boundingBox()
    return [b.x+x*b.width/390,b.y+y*b.height/844]
  }
  const actions=async()=>(await call('recording')).json.actions
  const says=text=>page.waitForFunction(t=>document.querySelector('.identity')?.textContent.includes(t),text)
  const idle=()=>page.waitForSelector('.screen:not(.busy)')

  // Another variant, one click for each facet the scene's variants differ in.
  await page.click('.segments.appearance button:text-is("深色")')
  await says('zh-Hans dark 390×844')
  assert.deepEqual(await page.locator('.facet').evaluateAll(all=>all.map(s=>s.getAttribute('aria-label'))),['语言','字号'])
  await idle()
  assert.equal(await page.locator('.live .status').count(),0,'a variant chosen is no reload')

  // 标注, the default: the wheel, a click and a drag reach no app.
  await page.mouse.move(...await on(40,600))
  await page.mouse.wheel(0,200)
  await page.mouse.click(...await on(100,240))
  // The note's field has focus at once.
  await page.waitForFunction(()=>document.activeElement?.matches('.marked-notes li textarea'))
  await page.keyboard.type('Submit sits too close to the field above')
  const [from,to]=[await on(16,96),await on(374,312)]
  await page.mouse.move(...from)
  await page.mouse.down()
  await page.mouse.move((from[0]+to[0])/2,(from[1]+to[1])/2,{steps:4})
  await page.mouse.move(...to,{steps:4})
  await page.mouse.up()
  await page.waitForFunction(()=>document.querySelectorAll('.marked-notes li').length===2 &&
    document.querySelector('.screen .box .pin')?.textContent==='2')
  assert.deepEqual(await actions(),[],'no press, drag or wheel of 标注 reaches the app')

  // 操作 App: a press acts on the control there and is named, what hits
  // nothing or changes nothing says so, typing goes to the field pressed,
  // the wheel scrolls the list under the pointer, and no note is made.
  await page.click('.segments.mode button:text-is("操作 App")')
  await page.waitForSelector('.screen.operating:not(.active)')
  await page.mouse.click(...await on(100,120))
  await page.waitForSelector('.type input')
  await page.fill('.type input','Ada')
  await page.click('.type button:not([disabled])')
  await page.waitForFunction(()=>document.querySelector('.type input').value==='')
  await idle()
  await page.mouse.click(...await on(100,240))
  await page.waitForFunction(()=>/刚点了「/.test(document.querySelector('.pressed')?.textContent||''))
  await idle()
  const status=(await call('inspect')).json.controls.find(c=>c.semanticId==='status').value
  assert.equal(status,'已登录：Ada')
  await capture('live','operating')
  await page.mouse.click(...await on(5,5))
  await says('这里没有能点的东西')
  await idle()
  await page.mouse.move(...await on(40,600))
  await page.mouse.wheel(0,150)
  for(let i=0;i<50&&!(await actions()).some(r=>r.action.kind==='scroll');i++)await page.waitForTimeout(100)
  const scrolls=(await actions()).filter(r=>r.action.kind==='scroll')
  assert(scrolls.length>0&&scrolls.every(r=>r.action.semanticId==='feed'&&r.action.deltaY>0),JSON.stringify(scrolls))
  await idle()
  assert.equal(await page.locator('.marked-notes li').count(),2,'操作 App makes no note')

  // Reload keeps the text and says so.
  await page.click('.side .reload')
  await page.waitForSelector('.live .status')
  assert.match(await page.innerText('.live .status'),/重载/)
  await idle()

  // The app has moved on; a note's number leads back to its own picture,
  // and its field takes the rest of its words.
  await page.click('.marked-notes .number >> nth=0')
  await page.waitForSelector('.screen.active:not(.operating) .pin')
  assert.equal(await page.locator('.screen.active .pin').count(),2)
  await page.fill('.marked-notes li >> nth=1 >> textarea','Tighten this group')
  await capture('live','annotating')

  // «复制上下文», the default on Enter, copies the selection's context for
  // the owner's own agent and opens its discussion; the notes stay.
  const count=cli('feedback').versions.length
  await page.press('.marked-notes li >> nth=1 >> textarea','Enter')
  await page.waitForSelector('.annotate .copied strong')
  assert.equal(await page.innerText('.annotate .copied strong'),'已复制')
  const context=await page.evaluate(()=>navigator.clipboard.readText())
  for (const said of [/Project: MoonlightConformance/,/Scene: Conformance \(scenario `moonlight.conformance`\), variant `zh-Hans dark 390×844`/,
    /Target: iOS · iPhone/,/Point at \([\d.]+, [\d.]+\) points; x 0\.2\d*, y 0\.28\d*/,/Hits `submit`/,/The owner wrote: "Tighten this group"/,
    /`moonlight image \d+ --point [\d.]+,[\d.]+ --box [\d.,]+ --out /,/`moonlight discuss \d+ proposal /])
    assert.match(context,said)
  const discussion=Number(context.match(/discussion (\d+)/)[1])
  assert.equal(await page.locator('.screen.active .pin').count(),2)
  await capture('live','copied')

  // «发反馈» files both notes on the same capture of the frame, under the
  // app's project as the provider answers it, the scene's title its screen.
  await page.click('.annotate .deliver')
  await page.waitForSelector('.annotate .sent')
  assert.match(await page.innerText('.annotate .sent'),/已发送 · 2 条 → 查看/)
  assert.match(await page.innerText('.annotate .sent'),/MoonlightConformance 未绑定，绑定后投递/)
  assert.equal(await page.locator('.screen .pin').count(),0)
  const versions=cli('feedback').versions
  assert.equal(versions.length,count+1)
  const shot=versions.find(v=>v.project==='MoonlightConformance')
  assert.deepEqual([shot.screen,shot.scenario,shot.variant],['Conformance','moonlight.conformance','zh-Hans dark 390×844'])
  // The session opened for the first target a device serves, the iPhone's.
  // A live capture is history: never current, never approved.
  assert.deepEqual([shot.target,shot.eligibility,shot.current,shot.observation.runtime.environment],['ios/iphone','live-capture',false,'device'])
  assert.equal(shot.annotations.length,2)
  const [point,area]=shot.annotations
  assert.deepEqual([point.width,point.height],[0,0])
  assert(Math.abs(point.x-100/390)<0.01&&Math.abs(point.y-240/844)<0.01,JSON.stringify(point))
  assert(Math.abs(area.x-16/390)<0.01&&Math.abs(area.width-358/390)<0.01&&Math.abs(area.height-216/844)<0.01,JSON.stringify(area))
  assert.equal(area.text,'Tighten this group')
  assert.match(await page.innerText('.live .host'),/目标 iOS · iPhone　实际宿主 iOS 26.2 · iPhone 真机/)
  await capture('live','sent')

  // An agent's session is its own: it cannot read the owner's, the owner's
  // token is no use without the owner's browser, and only the owner lists.
  const agent=await (await fetch(`${url}/live`,{method:'POST',headers:{'X-Moonlight':'live'},body:'{}'})).json()
  assert.equal(agent.role,'agent')
  assert.equal((await call('state',undefined,agent.token)).status,404)
  assert.equal((await fetch(`${url}/live/${session.id}/state`,{headers:{'X-Moonlight-Live':session.token}})).status,404)
  assert.equal((await fetch(`${url}/live`)).status,403)
  const listed=await page.evaluate(async ()=>(await fetch('/live')).json())
  assert.deepEqual(listed.sessions.map(s=>s.role).sort(),['agent','owner'])
  assert(!JSON.stringify(listed).includes(session.token))
  // Narrow, the frame takes a tap as a point, and the notes sit under it.
  await page.setViewportSize({width:390,height:844})
  const narrow=shooter(page,{images,touch:true,width:390,appearance:'light'})
  await narrow('live','sent')
  const small=await page.locator('.screen').boundingBox()
  await page.mouse.click(small.x+small.width/2,small.y+small.height*0.4)
  await page.waitForSelector('.screen.active .pin')
  await page.fill('.marked-notes li >> nth=0 >> textarea','Status line wraps')
  await narrow('live','annotating')
  await page.click('.annotate .discard')
  await page.waitForSelector('.screen:not(.active)')

  // The link opens 反馈 on those two notes alone, the box drawn on its
  // picture; the studio draws it on the version.
  await page.setViewportSize({width:1280,height:844})
  await page.click('.annotate .sent .view')
  await page.waitForFunction(()=>document.querySelectorAll('.feedback-row').length===2).catch(async e=>{throw new Error(page.url()+' '+await page.locator('.feedback-row').count()+' '+(await page.innerText('body')).slice(0,600))})
  assert.equal(await page.locator('.feedback-row .marked .box').count(),1)
  assert.equal(await page.locator('.feedback-row .marked .pin').count(),2)
  assert.match(await page.innerText('.inbox .only'),/现场发送的 2 条/)
  await capture('feedback','sent')
  await page.locator('.feedback-row').filter({hasText:'Tighten this group'}).locator('.original').click()
  await page.waitForSelector('.paper .box')
  await capture('studio','box')

  // The agent records back into the discussion; the owner reads it in 反馈's
  // «讨论» and on the version, a change beside the version after it.
  const write=(...args)=>cli('discuss',String(discussion),...args,'--agent','claude-code')
  const proposal=write('proposal','Move submit 8 points down, away from the field').entry
  write('proposal','Shrink the field above instead')
  write('decision','Move submit: the field keeps its height','--proposal',String(proposal),'--session','/Users/owner/.claude/projects/app/session.jsonl')
  const after=cli('feedback').versions.find(v=>v.project!=='MoonlightConformance').id
  write('change','Moved submit 8 points down','--commit','4f2a9c1e','--after',String(after))
  write('summary','Submit moved down; the field above is unchanged')
  const read=cli('discussion',String(discussion)).discussion
  assert.deepEqual(read.entries.map(e=>e.kind),['proposal','proposal','decision','change','summary'])
  await page.goto(url+'/#page=feedback')
  // The page reads the library on its next poll.
  await page.waitForFunction(()=>/讨论 #\d+ · 5 条记录/.test(document.querySelector('.talks')?.innerText||''),null,polled)
  await capture('feedback','discussions')
  await page.click('.talks .original')
  await page.waitForSelector('.notes .discussion.active .timeline .record',polled)
  assert.equal(await page.locator('.paper .box.discussion').count(),1)
  assert.match(await page.innerText('.timeline'),/Agent 记录/)
  await capture('studio','discussion')
  await page.click('.timeline .contrast')
  await page.waitForSelector('.pair')
  await capture('studio','change')

  // A provider listing one variant at two text sizes, told apart by its id
  // alone: a row each once the page is opened again, and the one picked is the one shown.
  const sizes=['large','accessibility3']
  const ids=sizes.map(size=>`iphone-6.3-light-es-${size}`)
  ids.forEach((id,i)=>Object.assign(profile.conformanceScenario.variants[i],{locale:'es',width:393,height:852,appearance:'light',id}))
  // Still signed in, the app chosen last opens with no press.
  await page.evaluate(()=>sessionStorage.clear())
  await page.goto(url)
  await page.getByRole('button',{name:'现场',exact:true}).click()
  const facet=page.locator('.facet[aria-label="变体"]')
  await facet.waitFor()
  assert.deepEqual(await facet.locator('option').allInnerTexts(),ids)
  await idle()
  await facet.selectOption(ids[1])
  await says(ids[1])
  await capture('live','sizes')
}

// The whole frame is in view, with its width or its height filled, at the
// window sizes of a laptop and a small tablet, whatever the platform.
async function fits(page,url) {
  const [variant]=profile.conformanceScenario.variants
  const was={...variant}
  try {
    for(const [platform,width,height] of [['iPhone',402,874],['iPad',1032,1376],['Mac',1280,800]]) {
      Object.assign(variant,{width,height})
      await page.evaluate(()=>sessionStorage.clear())
      await page.goto('about:blank')
      await page.setViewportSize({width:1440,height:900})
      await page.goto(url)
      await page.getByRole('button',{name:'现场',exact:true}).click()
      await page.waitForSelector('.screen img')
      await page.click(`.segments.platform button:text-is("${platform}")`)
      await page.waitForSelector(`.segments.platform button.active:text-is("${platform}")`)
      await page.waitForSelector('.screen:not(.busy) img')
      for(const size of [{width:1440,height:900},{width:1024,height:768}]) {
        await page.setViewportSize(size)
        const seen=await page.evaluate(()=>{
          const box=e=>{const {left,top,right,bottom,width,height}=document.querySelector(e).getBoundingClientRect();return {left,top,right,bottom,width,height}}
          return {screen:box('.screen'),stand:box('.stand'),page:[document.documentElement.scrollHeight,innerHeight]}
        })
        const said=`${platform} at ${size.width}×${size.height}: ${JSON.stringify(seen)}`
        const {screen,stand}=seen
        assert(screen.left>=stand.left-1&&screen.right<=stand.right+1&&screen.top>=stand.top-1&&screen.bottom<=stand.bottom+1&&stand.bottom<=size.height,said)
        assert(Math.abs(screen.width/screen.height-width/height)<0.01,said)
        assert(Math.abs(screen.width-stand.width)<1||Math.abs(screen.height-stand.height)<1,said)
        assert(seen.page[0]<=seen.page[1],'the page does not scroll: '+said)
      }
    }
  } finally {Object.assign(variant,was)}
}

// Two apps, BeanLog without an iPad or a Mac: the owner notes a scene of
// each, with one sign-in, and both notes are copied as one context and filed
// each under its own app's project, on the picture it was made on.
async function apps(t,page,images) {
  await t.stop()
  const state=t.env.XDG_STATE_HOME
  const running=[await registeredApp('TeaShelf',REFERENCE_HOSTS,state,[['shelf','茶架'],['detail','茶的详情'],['empty','没有茶']]),
    await registeredApp('BeanLog',REFERENCE_HOSTS.filter(h=>h.runtime.deviceFamily==='iphone'),state,[['list','豆子列表'],['brew','冲煮记录']])]
  try {
    await t.start({provider:false})
    await page.evaluate(()=>{sessionStorage.clear();localStorage.clear()})
    await page.context().grantPermissions(['clipboard-read','clipboard-write'],{origin:t.url})
    const nonces=[]
    page.on('request',r=>{if(r.url().endsWith('/owner/nonce'))nonces.push(r.url())})
    const app=name=>page.locator('.app-row').filter({hasText:name})
    const scene=title=>page.locator('.scene').filter({hasText:title})
    const enter=async()=>{
      await page.goto('about:blank')
      await page.goto(t.url)
      await page.getByRole('button',{name:'现场',exact:true}).click()
      await app('BeanLog').waitFor()
    }
    const shown=(name,title)=>page.waitForFunction(([name,title])=>
      document.querySelector('.identity .app-name')?.textContent===name &&
      document.querySelector('.identity .title')?.textContent===title &&
      document.querySelector('.screen:not(.busy) img'),[name,title])
    const wide=shooter(page,{images,touch:false,width:1280,appearance:'light'})
    const narrow=shooter(page,{images,touch:true,width:390,appearance:'light'})
    const both=async state=>{
      await wide('live',state)
      await page.setViewportSize({width:390,height:844})
      await narrow('live',state)
      await page.setViewportSize({width:1280,height:844})
    }
    const tap=async(x,y)=>{
      const b=await page.locator('.screen').boundingBox()
      await page.mouse.click(b.x+x*b.width,b.y+y*b.height)
    }
    await enter()
    // None is chosen for the owner: they choose, then sign in once.
    assert(await page.locator('.live .start').isDisabled())
    await app('TeaShelf').click()
    await page.click('.segments.platform button:text-is("Mac")')
    await both('choosing')
    await page.click('.live .start')
    await shown('TeaShelf','茶架')
    // ↓ goes to the next scene, but not from a field.
    await page.keyboard.press('ArrowDown')
    await shown('TeaShelf','茶的详情')
    await tap(0.3,0.2)
    await page.waitForFunction(()=>document.activeElement?.matches('.marked-notes textarea'))
    await page.keyboard.type('标题离顶太近')
    await page.keyboard.press('ArrowDown')
    await page.waitForTimeout(300)
    await shown('TeaShelf','茶的详情')

    // A scene of the other app, by one search, with no new sign-in: BeanLog
    // has no Mac, so it opens on its iPhone; the note is kept.
    await page.click('.find')
    await page.keyboard.type('冲煮')
    await scene('冲煮记录').click()
    await shown('BeanLog','冲煮记录')
    assert.equal(nonces.length,1,'the passkey is asked once')
    assert(await page.locator('.segments.platform button:text-is("iPad")').isDisabled())
    await page.fill('.find','')
    await both('fewer-platforms')
    await tap(0.5,0.5)
    await page.fill('.marked-notes li >> nth=1 >> textarea','按钮太小')
    assert.deepEqual(await page.locator('.marked-notes .place').allInnerTexts(),['TeaShelf · Mac · 茶的详情'])
    await both('two-apps')

    // One context holds both frames, in order, each with its own mark.
    await page.click('.annotate .hand')
    await page.waitForSelector('.annotate .copied strong')
    const context=await page.evaluate(()=>navigator.clipboard.readText())
    assert.match(context,/Frame 1 of 2: TeaShelf, 茶的详情\.[\s\S]*标题离顶太近[\s\S]*Frame 2 of 2: BeanLog, 冲煮记录\.[\s\S]*按钮太小/)

    // Its number leads back to the Mac scene of the first app.
    await page.click('.marked-notes .number >> nth=0')
    await shown('TeaShelf','茶的详情')
    await page.waitForSelector('.segments.platform button.active:text-is("Mac")')
    assert.equal(await page.locator('.screen.active .pin').count(),1)

    // One sending files each under its own app's project.
    await page.click('.annotate .deliver')
    await page.waitForSelector('.annotate .sent')
    await page.waitForFunction(()=>/已发送 · 2 条/.test(document.querySelector('.annotate .sent').textContent))
    const filed=t.cli('feedback').versions.filter(v=>['TeaShelf','BeanLog'].includes(v.project))
    assert.deepEqual(filed.map(v=>[v.project,v.screen,v.target,v.annotations.map(n=>n.text)]).sort(),
      [['BeanLog','冲煮记录','ios/iphone',['按钮太小']],['TeaShelf','茶的详情','macos/mac',['标题离顶太近']]])
    assert.equal(nonces.length,1,'still signed in, the passkey is not asked again')

    // Opened again, the last app chosen is there with no click.
    await enter()
    await page.waitForSelector('.screen img')
    assert.equal(await page.innerText('.identity .app-name'),'TeaShelf')
    await links(t,page,{running,shown,both,nonces})
    // One that stops leaves the list.
    await running.pop().close()
    await page.waitForFunction(()=>document.querySelectorAll('.app-row').length===1)
  } finally {
    await Promise.all(running.map(r=>r.close()))
  }
}

// The link an agent gives: printed by the command, it opens 现场 at its app,
// target, scenario and variant, after its provider restarted on another port
// too, waits where that does not run, and Back returns to the scene before.
async function links(t,page,{running,shown,both,nonces}) {
  // By its id, as two text sizes of one look are told apart (ADR 0012).
  const variant='iphone-6.3-light-es-accessibility3'
  // Never `t.cli`, which would keep the providers, in this process, from answering it.
  const print=async(app,target,scenario)=>JSON.parse((await promisify(execFile)(t.exe,['link',app,'--target',target,
    '--scenario',scenario,'--variant',variant,'--port',new URL(t.url).port],{env:t.env,timeout:15000})).stdout)
  const varied=on=>on.waitForFunction(id=>document.querySelector('.identity small')?.textContent.endsWith(id)&&
    document.querySelector('.screen:not(.busy) img'),variant)
  const at=async(on,name,platform,title)=>{
    await on.waitForFunction(([name,title])=>document.querySelector('.identity .app-name')?.textContent===name&&
      document.querySelector('.identity .title')?.textContent===title,[name,title]).catch(async e=>{throw new Error(e.message+await on.innerText('body'))})
    await on.waitForSelector(`.segments.platform button.active:text-is("${platform}")`)
    await varied(on)
  }
  const mac=await print('TeaShelf','macos/mac','detail'),iphone=await print('TeaShelf','ios/iphone','empty')
  assert.deepEqual({...iphone,url:''},{url:'',app:'TeaShelf (https://example.invalid/TeaShelf.git)',
    target:'ios/iphone',scenario:'empty',variant})
  assert(mac.url.startsWith(t.url+'/#page=live&app=TeaShelf'),mac.url)
  // Opened in a new tab by the owner signed in, it is there with no press.
  for(const [link,platform,title] of [[mac,'Mac','茶的详情'],[iphone,'iPhone','没有茶']]) {
    const [tab]=await Promise.all([page.waitForEvent('popup'),
      page.evaluate(url=>{window.open(url,'_blank','noopener')},link.url)])
    await tab.setViewportSize({width:1280,height:844})
    await at(tab,'TeaShelf',platform,title)
    assert.equal(tab.url(),link.url,'the address stays the link')
    // A reload stays there, and the control copies the same link.
    await tab.reload()
    await at(tab,'TeaShelf',platform,title)
    await tab.click('.side .link')
    await tab.waitForFunction(()=>/链接已复制/.test(document.querySelector('.live .status')?.textContent))
    assert.equal(await tab.evaluate(()=>navigator.clipboard.readText()),link.url)
    await tab.close()
  }
  // Signed out, it goes there after the one sign-in.
  await page.context().clearCookies()
  await page.evaluate(()=>{sessionStorage.clear();localStorage.clear()})
  await page.goto('about:blank')
  await page.goto(mac.url)
  const before=nonces.length
  await page.click('.live .start:not([disabled])')
  await at(page,'TeaShelf','Mac','茶的详情')
  assert.equal(nonces.length,before+1)
  // Back returns to the scene shown before, within the app and across two.
  await page.locator('.scene').filter({hasText:'没有茶'}).click()
  await at(page,'TeaShelf','Mac','没有茶')
  await page.locator('.app-row').filter({hasText:'BeanLog'}).click()
  await shown('BeanLog','豆子列表')
  await page.goBack()
  await at(page,'TeaShelf','Mac','没有茶')
  await page.goBack()
  await at(page,'TeaShelf','Mac','茶的详情')
  await page.goForward()
  await at(page,'TeaShelf','Mac','没有茶')

  // Its provider gone, the link waits, naming the app, and opens by itself
  // once it registers, at another port.
  const was=new URL(running[0].url).port
  await running.shift().close()
  await page.goto('about:blank')
  await page.goto(iphone.url)
  await page.waitForFunction(()=>/正在等 TeaShelf.*的 iPhone/.test(document.querySelector('.gate .awaited')?.textContent))
  await page.waitForFunction(()=>document.querySelectorAll('.app-row').length===1&&!document.querySelector('.gate .start'))
  await both('waiting')
  running.unshift(await registeredApp('TeaShelf',REFERENCE_HOSTS,t.env.XDG_STATE_HOME,[['shelf','茶架'],['detail','茶的详情'],['empty','没有茶']]))
  assert.notEqual(new URL(running[0].url).port,was)
  await at(page,'TeaShelf','iPhone','没有茶')
  assert.equal(nonces.length,before+1,'the passkey is asked once')
  assert.deepEqual(await print('TeaShelf','ios/iphone','empty'),iphone,'the link is the same at the new port')
  // A scene that is gone says so, and the app opens at its first.
  await page.goto('about:blank')
  await page.goto(iphone.url.replace('scenario=empty','scenario=harvest'))
  await shown('TeaShelf','茶架')
  assert.match(await page.innerText('.live .status'),/已经没有链接里的场景 harvest/)
  await both('gone')
  console.log('Links to one scene: opened, reloaded, gone back from, waited for and gone, passed')
}

// Two apps that share no scene, as Felix had them on 2026-12-17: the owner goes from one to
// the other across a session that ended as its provider was replaced, and a
// reload. Each opens at its own first scene, and nothing is said of a scene.
async function strangers(t,page) {
  await t.stop()
  const state=t.env.XDG_STATE_HOME
  const beans=[['list-loaded','豆子列表'],['brew','冲煮记录']]
  const habits=[['list','习惯'],['streak','连续打卡']]
  const running=[await registeredApp('BeanLog',REFERENCE_HOSTS,state,beans),
    await registeredApp('HabitStreaks',REFERENCE_HOSTS,state,habits)]
  const said=[]
  page.on('request',r=>{if(r.method()==='POST'&&new URL(r.url()).pathname==='/live')said.push(r.postData())})
  try {
    await t.start({provider:false})
    const app=name=>page.locator('.app-row').filter({hasText:name})
    const status=()=>page.innerText('.live .status').catch(()=>'')
    const shown=async(name,title)=>{
      await page.waitForFunction(([name,title])=>
        document.querySelector('.identity .app-name')?.textContent===name &&
        document.querySelector('.identity .title')?.textContent===title &&
        document.querySelector('.screen:not(.busy) img'),[name,title]).catch(async e=>{throw new Error(e.message+'\n'+await page.innerText('body'))})
      assert.doesNotMatch(await status(),/回不到|没有[^，]*场景|no scenario/,`${name}: ${await status()}`)
    }
    await page.goto('about:blank')
    await page.goto(t.url+'/#page=live')
    await app('BeanLog').click()
    await page.click('.live .start:not([disabled])')
    await shown('BeanLog','豆子列表')
    // BeanLog's provider is replaced, as tide-xcode's upgrade does: its
    // session ends, and goes on once it is back.
    await running.shift().close()
    await page.waitForFunction(()=>document.querySelectorAll('.app-row').length===1)
    running.push(await registeredApp('BeanLog',REFERENCE_HOSTS,state,beans))
    await shown('BeanLog','豆子列表')
    await app('HabitStreaks').click()
    await shown('HabitStreaks','习惯')
    await page.reload()
    await shown('HabitStreaks','习惯')
    // The same, the provider gone while another app is chosen.
    await running.shift().close()
    await page.waitForFunction(()=>document.querySelectorAll('.app-row').length===1)
    await app('BeanLog').click()
    await shown('BeanLog','豆子列表')
    running.push(await registeredApp('HabitStreaks',REFERENCE_HOSTS,state,habits))
    await page.reload()
    await shown('BeanLog','豆子列表')
    await app('HabitStreaks').click()
    await shown('HabitStreaks','习惯')
    // A link to a scene the app has not says so, once, and shows its first.
    await page.goto('about:blank')
    await page.goto(`${t.url}/#page=live&app=${encodeURIComponent('HabitStreaks (https://example.invalid/HabitStreaks.git)')}&scenario=list-loaded`)
    await page.waitForFunction(()=>/已经没有链接里的场景 list-loaded/.test(document.querySelector('.live .status')?.textContent))
    assert.equal(await page.innerText('.identity .title'),'习惯')
    await app('BeanLog').click()
    await shown('BeanLog','豆子列表')
    const asked=said.map(b=>JSON.parse(b||'{}')).filter(b=>b.scenario)
    assert(asked.every(b=>(b.app.startsWith('BeanLog')?beans:habits).some(([id])=>id===b.scenario)),JSON.stringify(said))
    console.log('Two apps that share no scene, across an ended session and a reload, passed')
  } finally {
    await Promise.all(running.map(r=>r.close()))
  }
}
