// The owner's verdicts in the packaged browser: a passkey held by Chromium's
// virtual authenticator stands in for the owner's device, and an agent's
// browser holds a key of its own. No credential is stored anywhere.
import {mkdirSync,writeFileSync} from 'node:fs'
import {join} from 'node:path'
import assert from 'node:assert/strict'
import {main,rendered,ingest,captured,pinTimes,sourceRoot,shooter,publish} from './fixture.mjs'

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
  await shows('zh-Hans dark 390×844','2 / 2')
  await page.click('.console .next')
  await shows(first,'1 / 2')
  await page.keyboard.press('ArrowLeft')
  await shows('zh-Hans dark 390×844','2 / 2')
  await page.focus('.type input')
  await page.keyboard.press('ArrowRight')
  await page.waitForTimeout(300)
  await shows('zh-Hans dark 390×844','2 / 2')
  await page.getByRole('button',{name:/姓名/}).click()
  await page.fill('.type input','Ada')
  await page.click('.type button')
  await page.waitForFunction(()=>document.querySelector('.type input').value==='')
  const box=await page.locator('.screen').boundingBox()
  await page.mouse.click(box.x+100*box.width/390,box.y+240*box.height/844)
  let status
  for (let i=0;i<50 && status!=='已登录：Ada';i++) {
    const {json}=await call('inspect')
    status=json.controls.find(c=>c.semanticId==='status').value
    await page.waitForTimeout(100)
  }
  assert.equal(status,'已登录：Ada')

  // The wheel over the scene's list scrolls it in the app: the row below
  // its end comes into the inspection and the console's controls.
  await page.$eval('.scene',s=>{s.scrollTop=s.scrollHeight})
  const shown=await page.locator('.screen').boundingBox()
  const at={x:shown.x+40*shown.width/390,y:shown.y+600*shown.height/844}
  assert(at.y>0&&at.y<844,`the list is on screen: ${JSON.stringify(shown)}`)
  await page.mouse.move(at.x,at.y)
  await page.mouse.wheel(0,200)
  await page.waitForSelector('.control small:text-is("message:5")')
  assert((await call('inspect')).json.controls.some(c=>c.semanticId==='message:5'))
  const scrolls=(await call('recording')).json.actions.filter(r=>r.action.kind==='scroll')
  assert(scrolls.length>0&&scrolls.every(r=>r.action.semanticId==='feed'))
  // Over no list the wheel pans the frame in the browser and reaches nothing.
  await page.mouse.move(shown.x+100*shown.width/390,shown.y+240*shown.height/844)
  await page.mouse.wheel(0,-200)
  await page.waitForTimeout(300)
  assert.equal((await call('recording')).json.actions.filter(r=>r.action.kind==='scroll').length,scrolls.length)

  // Reload keeps the text and says so; the frame is shown, never kept.
  await page.click('.console .reload')
  await page.waitForSelector('.live .status')
  assert.match(await page.innerText('.live .status'),/重载/)
  const before=cli('feedback').versions.length
  await page.fill('.capture input >> nth=0','Reference')
  await page.fill('.capture input >> nth=1','Sign in')
  await page.click('.capture button')
  await page.waitForFunction(()=>document.querySelector('.live .status')?.textContent.includes('已截取'))
  const versions=cli('feedback').versions
  assert.equal(versions.length,before+1)
  const shot=versions.find(v=>v.project==='Reference')
  assert.equal(shot.variant,'zh-Hans dark 390×844')
  assert.equal(shot.scenario,'moonlight.conformance')
  // The session opened for the first target a device serves, the iPhone's.
  assert.deepEqual([shot.target,shot.eligibility,shot.observation.runtime.environment],['ios/iphone','','device'])
  assert.match(await page.innerText('.live .host'),/目标 iOS · iPhone　实际宿主 iOS 26.2 · iPhone 真机/)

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
  await capture('live','owner')
  await page.setViewportSize({width:390,height:844})
  await shooter(page,{images,touch:true,width:390,appearance:'light'})('live','owner')
}
