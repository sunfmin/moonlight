// The owner's verdicts in the packaged browser: a passkey held by Chromium's
// virtual authenticator stands in for the owner's device, and an agent's
// browser holds a key of its own. No credential is stored anywhere.
import {mkdirSync,writeFileSync} from 'node:fs'
import {join} from 'node:path'
import {profile} from 'moonlight-protocol/conformance/profile.mjs'
import assert from 'node:assert/strict'
import {REFERENCE_HOSTS} from 'moonlight-protocol/conformance/provider.mjs'
import {main,rendered,ingest,captured,pinTimes,registeredApp,sourceRoot,shooter,publish} from './fixture.mjs'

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

async function passkey(page) {
  const cdp=await page.context().newCDPSession(page)
  await cdp.send('WebAuthn.enable')
  await cdp.send('WebAuthn.addVirtualAuthenticator',{options:{protocol:'ctap2',transport:'internal',
    hasResidentKey:true,hasUserVerification:true,isUserVerified:true,automaticPresenceSimulation:true}})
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
  const {browser,url,cli,images}=t
  const script=ledger(t)
  const local=url.replace('127.0.0.1','localhost')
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

  // On 127.0.0.1 the approve tool moves to localhost, the passkey's origin.
  await page.goto(url)
  await page.locator('.project').filter({hasText:'Atlas'}).first().click()
  await page.waitForSelector('.flows .flow')
  assert.match(await page.innerText('.flows'),/Edit the trail[\s\S]*editor · draft[\s\S]*Save[\s\S]*editor · saved/)
  await page.locator('.print').first().click()
  await page.waitForSelector('.verdict.open')
  await page.click('.tools .approve')
  await page.waitForURL(u=>u.hostname==='localhost')
  await page.waitForSelector('.verdict')
  assert.equal(new URL(page.url()).hostname,'localhost')
  // The owner enrolls once and approves: two ceremonies of their passkey.
  await page.click('.tools .approve')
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
  await page.setViewportSize({width:1280,height:844})
  await apps(t,page,manifest)
  console.log('Owner choosing between live apps passed')
  await page.close()
  return manifest
}

// The owner's live session: signed in with the passkey, it drives the
// reference provider's scene, captures a frame, and stays out of reach of
// an agent's session and token.
async function live(page,{url,cli,capture,images}) {
  await page.goto(url)
  await page.getByRole('button',{name:'现场',exact:true}).click()
  await page.click('.live .start')
  await page.waitForSelector('.screen img')
  await page.waitForSelector('.control')
  const session=await page.evaluate(()=>JSON.parse(sessionStorage.getItem('moonlight-live')))
  assert.equal(session.role,'owner')
  const call=(path,body,token=session.token,id=session.id)=>page.evaluate(async ([path,body,token,id])=>{
    const r=await fetch(`/live/${id}/${path}`,body?{method:'POST',body,headers:{'X-Moonlight':'live','X-Moonlight-Live':token}}:{headers:{'X-Moonlight-Live':token}})
    return {status:r.status,json:await r.json().catch(()=>null)}
  },[path,body,token,id])

  // Another variant, from the list, by the next and by the arrows; in a
  // field the arrows stay in it.
  const shows=(label,count)=>page.waitForFunction(([label,count])=>
    document.querySelector('.identity')?.textContent.includes(label) &&
    document.querySelector('.rail .pick.active')?.textContent===label &&
    document.querySelector('.console .steps span')?.textContent===count,[label,count])
  const first=await page.innerText('.rail .pick >> nth=0')
  assert.equal(await page.locator('.rail .scenario small').count(),1)
  await page.click('.rail .pick >> nth=1')
  await shows('zh-Hans dark 390×844','2 / 4')
  // The third and fourth are the first at two text sizes, each in its label.
  const labels=await page.locator('.rail .pick').allInnerTexts()
  assert.deepEqual(labels.slice(2),[`${first} large`,`${first} accessibility3`])
  await page.click('.console .next')
  await shows(labels[2],'3 / 4')
  await page.keyboard.press('ArrowLeft')
  await shows('zh-Hans dark 390×844','2 / 4')
  await page.focus('.type input')
  await page.keyboard.press('ArrowRight')
  await page.waitForTimeout(300)
  await shows('zh-Hans dark 390×844','2 / 4')
  await page.getByRole('button',{name:/姓名/}).click()
  await page.fill('.type input','Ada')
  await page.click('.type button')
  await page.waitForFunction(()=>document.querySelector('.type input').value==='')
  // The app is acted on from the console only: submit is its control there.
  const actions=async()=>(await call('recording')).json.actions.length
  await page.locator('.control').filter({has:page.locator('small',{hasText:/^submit$/})}).click()
  let status
  for (let i=0;i<50 && status!=='已登录：Ada';i++) {
    const {json}=await call('inspect')
    status=json.controls.find(c=>c.semanticId==='status').value
    await page.waitForTimeout(100)
  }
  assert.equal(status,'已登录：Ada')

  // The console's ↓ beside the list scrolls it in the app: the row below
  // its end comes into the inspection and the console's controls.
  await page.waitForFunction(()=>!document.querySelector('.scrolls .down')?.disabled)
  await page.locator('.scrolls li').filter({has:page.locator('small',{hasText:/^feed$/})}).locator('.down').click()
  await page.waitForSelector('.control small:text-is("message:5")')
  assert((await call('inspect')).json.controls.some(c=>c.semanticId==='message:5'))
  const scrolls=(await call('recording')).json.actions.filter(r=>r.action.kind==='scroll')
  assert(scrolls.length===1&&scrolls[0].action.semanticId==='feed'&&scrolls[0].action.deltaY>0)
  // The wheel over the frame, over the list too, only pans the picture: the
  // app sees nothing.
  await page.$eval('.scene',s=>{s.scrollTop=s.scrollHeight})
  const shown=await page.locator('.screen').boundingBox()
  const at=(x,y)=>({x:shown.x+x*shown.width/390,y:shown.y+y*shown.height/844})
  const list=at(40,600)
  assert(list.y>0&&list.y<844,`the list is on screen: ${JSON.stringify(shown)}`)
  const before=await actions()
  await page.mouse.move(list.x,list.y)
  await page.mouse.wheel(0,200)
  await page.waitForTimeout(300)

  // Reload keeps the text and says so.
  await page.click('.console .reload')
  await page.waitForSelector('.live .status')
  assert.match(await page.innerText('.live .status'),/重载/)
  await page.waitForFunction(()=>!document.querySelector('.console .reload')?.disabled)
  // The reloaded frame is the one shown before it is annotated.
  const reloaded=(await call('state')).json.state.frame
  await page.waitForFunction(n=>document.querySelector('.identity')?.textContent.includes(`第 ${n} 帧`),reloaded)

  // A click on the frame acts on nothing: it freezes the frame and drops a
  // numbered point. A drag draws a numbered box on the same frame.
  const acted=await actions()
  assert.equal(acted,before,'the wheel over the frame reaches no app')
  await page.$eval('.scene',s=>{s.scrollTop=0})
  await page.evaluate(()=>scrollTo(0,0))
  const framed=await page.locator('.screen').boundingBox()
  const on=(x,y)=>({x:framed.x+x*framed.width/390,y:framed.y+y*framed.height/844})
  const submit=on(100,240)
  await page.mouse.click(submit.x,submit.y)
  await page.waitForSelector('.screen.active .pin')
  // The note's field takes the keys without moving the frame under the
  // pointer.
  assert.deepEqual(await page.locator('.screen').boundingBox(),framed)
  const [from,to]=[on(16,96),on(374,312)]
  await page.mouse.move(from.x,from.y)
  await page.mouse.down()
  await page.mouse.move((from.x+to.x)/2,(from.y+to.y)/2,{steps:4})
  await page.mouse.move(to.x,to.y,{steps:4})
  await page.mouse.up()
  await page.waitForFunction(()=>document.querySelectorAll('.annotate li').length===2 &&
    document.querySelector('.screen .box .pin')?.textContent==='2',null,{timeout:3000}).catch(async e=>{
    throw new Error(e.message+' '+await page.innerHTML('.screen')+' | '+await page.innerText('.annotate'))
  })
  assert.equal(await actions(),acted,'a click or a drag on the frame sends no action')
  assert(await page.locator('.annotate .deliver').isDisabled())
  // Frozen, the console's actions wait, so the app stays on the frame.
  assert(await page.locator('.console .reload').isDisabled())
  await page.fill('.annotate li >> nth=0 >> input','Submit sits too close to the field above')
  await page.fill('.annotate li >> nth=1 >> input','Tighten this group')
  await page.mouse.move(0,0)
  assert(!await page.locator('.annotate .hand').isDisabled())
  await capture('live','annotating')

  // «复制上下文», the default on Enter, copies the selection's context for
  // the owner's own agent and opens its discussion; the frame stays frozen.
  const count=cli('feedback').versions.length
  await page.press('.annotate li >> nth=1 >> input','Enter')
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
  await page.fill('.annotate li >> nth=0 >> input','Status line wraps')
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
  await page.goto(url)
  await page.getByRole('button',{name:'现场',exact:true}).click()
  await page.click('.live .start')
  await page.waitForFunction(()=>document.querySelectorAll('.rail .pick').length===4)
  const rows=(await page.locator('.rail .pick').allInnerTexts()).slice(0,2)
  assert.deepEqual(rows,ids.map(id=>`es light 393×852 · ${id}`))
  await page.click('.rail .pick >> nth=1')
  await shows(rows[1],'2 / 4')
  await capture('live','sizes')
  await page.setViewportSize({width:390,height:844})
  await narrow('live','sizes')
  assert(await page.$eval('.live .rail',r=>r.scrollWidth<=r.clientWidth),'a long row is cut off at the rail')
}

// Two apps, both on the iPhone, one on the Mac too: the owner chooses one,
// its name stays with the scene, another opens with no second passkey, and
// the last one chosen is chosen when the page is opened again.
async function apps(t,page,images) {
  await t.stop()
  const state=t.env.XDG_STATE_HOME
  const running=[await registeredApp('TeaShelf',REFERENCE_HOSTS,state),
    await registeredApp('BeanLog',REFERENCE_HOSTS.filter(h=>h.runtime.platform!=='macos'),state)]
  try {
    await t.start({provider:false})
    await page.evaluate(()=>{sessionStorage.clear();localStorage.clear()})
    const nonces=[]
    page.on('request',r=>{if(r.url().endsWith('/owner/nonce'))nonces.push(r.url())})
    const enter=async()=>{
      await page.goto('about:blank')
      await page.goto(t.url.replace('127.0.0.1','localhost'))
      await page.getByRole('button',{name:'现场',exact:true}).click()
      await page.waitForSelector('.live select.app-choice')
    }
    const shown=css=>page.$eval(css,s=>s.selectedOptions[0].textContent)
    await enter()
    // None is chosen for the owner: they choose, the app before its platform.
    assert.deepEqual(await page.locator('select.app-choice option').allInnerTexts(),['选一个 App…','BeanLog','TeaShelf'])
    assert(await page.locator('.live .start').isDisabled())
    assert.equal(await page.locator('select.platform').count(),0)
    await page.selectOption('select.app-choice',{label:'TeaShelf'})
    await page.selectOption('select.platform','macos/mac')
    await shooter(page,{images,touch:false,width:1280,appearance:'light'})('live','choosing')
    await page.setViewportSize({width:390,height:844})
    await shooter(page,{images,touch:true,width:390,appearance:'light'})('live','choosing')
    await page.setViewportSize({width:1280,height:844})
    await page.click('.live .start')
    await page.waitForSelector('.screen img')
    assert.equal(await page.innerText('.identity .app-name'),'TeaShelf')
    assert.equal(nonces.length,1)
    // Another app: BeanLog has no Mac, so its first platform is chosen.
    await page.click('.live .leave')
    await page.selectOption('select.app-choice',{label:'BeanLog'})
    await page.waitForFunction(()=>document.querySelector('select.platform').value==='ios/iphone')
    assert.equal(await shown('select.app-choice'),'BeanLog')
    await page.click('.live .start')
    await page.waitForSelector('.screen img')
    assert.equal(await page.innerText('.identity .app-name'),'BeanLog')
    assert.match(await page.innerText('.live .host'),/目标 iOS · iPhone/)
    assert.equal(nonces.length,1,'still signed in, the passkey is not asked again')
    await page.click('.live .leave')
    await enter()
    assert.equal(await shown('select.app-choice'),'BeanLog')
    // One that stops leaves the list; alone, the other needs no choice.
    await running.pop().close()
    await page.waitForSelector('.live p.app-name')
    assert.equal(await page.innerText('.live p.app-name'),'TeaShelf')
  } finally {
    await Promise.all(running.map(r=>r.close()))
  }
}
