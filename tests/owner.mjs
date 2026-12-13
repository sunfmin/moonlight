// The owner's verdicts in the packaged browser: a passkey held by Chromium's
// virtual authenticator stands in for the owner's device, and an agent's
// browser holds a key of its own. No credential is stored anywhere.
import {DatabaseSync} from 'node:sqlite'
import {mkdirSync,writeFileSync,rmSync} from 'node:fs'
import {join} from 'node:path'
import assert from 'node:assert/strict'
import {shooter} from './render.mjs'

async function passkey(page) {
  const cdp=await page.context().newCDPSession(page)
  await cdp.send('WebAuthn.enable')
  await cdp.send('WebAuthn.addVirtualAuthenticator',{options:{protocol:'ctap2',transport:'internal',
    hasResidentKey:true,hasUserVerification:true,isUserVerified:true,automaticPresenceSimulation:true}})
}

// A project whose source repository holds one flow of a trot-cli ledger.
function ledger(cwd,file) {
  const root=join(cwd,'atlas-repo')
  mkdirSync(join(root,'qa/flows/save'),{recursive:true})
  mkdirSync(join(root,'e2e'),{recursive:true})
  const flow={kind:'trot-cli.flow',version:1,name:'save',title:'Save a trail',description:'Edit a trail and keep it',
    engine:'scene',script:'e2e/save.spec.ts',steps:[
      {name:'Edit the trail',description:'Type a new name',screen:'editor',state:'draft'},
      {name:'Save',description:'The trail is kept',screen:'editor',state:'saved'}]}
  writeFileSync(join(root,'qa/flows/save/flow.json'),JSON.stringify(flow))
  const script=join(root,'e2e/save.spec.ts')
  writeFileSync(script,"await $('~save').click(); await expect($('~status')).toHaveText('Saved')\n")
  const db=new DatabaseSync(file)
  db.prepare("UPDATE sources SET root=? WHERE project='Atlas'").run(root)
  db.close()
  return script
}

// Gives the submissions made here the fixed times render.mjs gives the
// others, and shows them, so the pictures stay the same run to run.
async function steady(page,file,ready) {
  const db=new DatabaseSync(file)
  db.exec("UPDATE submissions SET submitted=strftime('%Y-%m-%dT%H:%M:%fZ','2026-01-15 08:00:00',id||' hours')")
  db.close()
  await page.reload()
  await page.waitForSelector(ready)
}

export async function owner({browser,url,cli,cwd,env,images,settle}) {
  const script=ledger(cwd,env.MOONLIGHT_DB)
  const local=url.replace('127.0.0.1','localhost')
  const lake=()=>cli('feedback').versions.find(v=>v.project==='Atlas'&&v.screen==='Lake')
  const verdicts=()=>cli('verdicts')
  assert.equal(verdicts().owner,null)

  const dir='_build/renders'
  const manifest={}
  const page=await browser.newPage({viewport:{width:1280,height:844},timezoneId:'UTC',locale:'zh-CN',
    colorScheme:'light',reducedMotion:'reduce',deviceScaleFactor:1})
  page.setDefaultTimeout(10000)
  await passkey(page)
  await page.clock.setFixedTime(new Date('2026-01-15T17:00:00Z'))
  const capture=shooter(page,{dir,images:manifest,settle,touch:false,width:1280,appearance:'light'})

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
  await page.waitForSelector('.verdict.approved')
  const first=verdicts()
  assert.match(first.owner.key,/^[0-9a-f]{64}$/)
  assert.equal(first.verdicts.length,1)
  assert.deepEqual([first.verdicts[0].verified,first.verdicts[0].current,first.verdicts[0].subject.screen],[true,true,'Lake'])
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
  await page.waitForSelector('.flows .verdict.approved')
  const ridge=cli('feedback').versions.find(v=>v.project==='Atlas'&&v.screen==='Ridge')
  assert(cli('request','--version',String(ridge.id),'--note','Spacing adjusted').changed)
  await page.locator('.prints article').filter({hasText:'Ridge'}).locator('.print').click()
  await page.waitForSelector('.notes .verdict.requested')
  assert.match(await page.innerText('.notes .verdict'),/代理请求认可：Spacing adjusted/)
  assert.equal(verdicts().verdicts.length,2)

  // Save now discards: the screen renders the same bytes, so the visual
  // approval stands, while the flow's changed outcome reopens it.
  writeFileSync(join(cwd,'same.png'),images[2])
  cli('ingest','Atlas','--shot','Lake=same.png')
  writeFileSync(script,"await $('~save').click(); await expect($('~status')).toHaveText('Discarded')\n")
  const after=verdicts().verdicts
  assert.deepEqual(after.map(v=>[v.subject.kind,v.current,v.reason]),
    [['visual',true,''],['flow',false,'动作或预期结果变了']])
  await page.click('.back')
  await page.waitForSelector('.flows .verdict.reopened')
  assert.match(await page.innerText('.flows .verdict'),/需要重新认可：动作或预期结果变了。范围：流程 Save a trail/)
  await steady(page,env.MOONLIGHT_DB,'.flows .verdict.reopened')
  await capture('gallery','flows')

  // New bytes for Lake reopen its visual approval, with the reason.
  writeFileSync(join(cwd,'same.png'),images[0])
  const next=cli('ingest','Atlas','--shot','Lake=same.png').versions[0]
  rmSync(join(cwd,'same.png'))
  assert.equal(verdicts().verdicts[0].reason,`新版本 r${next.revision} 取代了认可的 r${next.revision-1}`)
  const fresh=page.locator('.prints article').filter({hasText:'Lake'}).filter({hasText:`v${next.revision}`})
  await fresh.waitFor()
  await fresh.locator('.print').click()
  await page.waitForSelector('.notes .verdict.reopened')
  assert.match(await page.innerText('.notes .verdict'),/需要重新认可：新版本 r\d+ 取代了认可的 r\d+。范围：Lake。/)
  await steady(page,env.MOONLIGHT_DB,'.notes .verdict.reopened')
  await capture('studio','reopened')
  await page.close()
  console.log('Owner enrollment, visual and flow verdicts, requests, forgery and invalidation passed')
  return manifest
}
