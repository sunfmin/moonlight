import {chromium} from 'playwright-core'
import {execFileSync,spawn} from 'node:child_process'
import {once} from 'node:events'
import {mkdtempSync,rmSync,writeFileSync,copyFileSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {createHash} from 'node:crypto'
import assert from 'node:assert/strict'
import {centers,mark,anchored} from './checks.mjs'
import {screenshot,captured} from './fixture.mjs'
import {provider} from './live.mjs'

const cwd = mkdtempSync(join(tmpdir(),'moonlight-'))
const exe = join(cwd,'moonlight')
copyFileSync(process.argv[2],exe)
const env = {...process.env,PATH:cwd,FACTORIUM_DB:join(cwd,"tracker.json"),MOONLIGHT_DB:join(cwd,'reviews.db')}
function cli(...args) {
  return JSON.parse(execFileSync(exe,args,{cwd,env,encoding:'utf8',timeout:15000}))
}
// The Moonlight Protocol's reference provider stands in for an app's scenes.
const fixture=await provider()
const servers=[]
let browser, url
async function stop() {
  for(const server of servers.splice(0)){
    if(server.exitCode!==null || server.signalCode)continue
    const ended = once(server,'exit')
    server.kill('SIGTERM')
    await ended
  }
}
async function start() {
  const server=spawn(exe,['serve','--port','0','--provider',fixture.url],{cwd,env,stdio:['ignore','pipe','inherit']})
  servers.push(server)
  const [data]=await once(server.stdout,'data',{signal:AbortSignal.timeout(10000)})
  url=JSON.parse(data).url
  assert.match(url,/^http:\/\/127\.0\.0\.1:\d+$/)
}
const errors=[]
async function open(width) {
  const page=await browser.newPage({viewport:{width,height:844},hasTouch:width<1000,
    deviceScaleFactor:1,colorScheme:'light',reducedMotion:'reduce'})
  // Each wait judges a settled state; the bound leaves a loaded gate host room
  // (10 s timed out at load 111, cpu_busy 99, on the Studio, 2026-12-13).
  page.setDefaultTimeout(30000)
  page.on('pageerror',e=>errors.push(e.message))
  page.on('console',m=>{if(m.type()==='error') console.error(m.text())})
  await page.goto(url)
  return page
}
async function settle(page) {
  await page.evaluate(async()=>{
    await Promise.all([...document.images].map(img=>img.decode()))
    await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(()=>resolve())))
  })
}
async function scroll(page,y) {
  await settle(page)
  await page.evaluate(y=>window.scrollTo(0,y),y)
  assert.equal(await page.evaluate(()=>scrollY),y)
}
async function restored(page,y) {
  await page.waitForFunction(y=>scrollY===y,y)
  await settle(page)
  assert.equal(await page.evaluate(()=>scrollY),y)
}

try {
  browser=await chromium.launch({
    // Keep scaled PNG edges identical across full and partial tile repaints.
    args:['--disable-gpu','--disable-gpu-rasterization']
  })
  await start()
  const page=await open(1280)
  await page.waitForSelector('.empty code')
  const images=[]
  for(let i=0;i<4;i++) {
    const bytes=await screenshot(page,i)
    images.push(bytes)
    writeFileSync(join(cwd,i+'.png'),bytes)
    // Atlas renders on the iPhone, as its provider captured it.
    writeFileSync(join(cwd,i+'.json'),captured(bytes))
  }
  for(const project of ['Delta','Summit','Coast','Grove']) {
    cli('ingest',project,'--shot','Lake=0.png','--shot','Ridge=1.png')
  }
  const batch=['ingest','Atlas','--shot','Lake=0.json','--shot','Ridge=1.json','--shot','Valley=2.json']
  const first=cli(...batch)
  assert.equal(first.versions[0].digest,createHash('sha256').update(images[0]).digest('hex'))
  assert.equal(cli(...batch).changed,false)
  const updated=cli('ingest','Atlas','--shot','Lake=3.json')
  assert.equal(updated.versions[0].revision,2)
  for(let i=0;i<4;i++){rmSync(join(cwd,i+'.png'));rmSync(join(cwd,i+'.json'))}
  await page.reload()
  if(process.env.MOONLIGHT_TEST_REX) await (await import("./rex.mjs")).throughRex(browser,url)
  await page.waitForSelector('.entry')
  assert.equal(await page.locator('.entry').count(),6)
  await (await import("./navigation.mjs")).navigation(page,browser)
  await scroll(page,380)
  await page.locator('.project').nth(1).click()
  await page.waitForSelector('.prints')
  assert.equal(await page.locator('.print').count(),3)
  await page.locator('.print').first().click()
  await page.click('.compare')
  await page.waitForSelector('.pair')
  await settle(page)
  const originals=await page.locator('.paper img').evaluateAll(imgs=>imgs.map(i=>i.getAttribute('src')))
  assert.deepEqual(originals,[first,updated].map(r=>'/image/'+r.versions[0].digest))
  await page.click('.zoom')
  await page.waitForSelector('.zoomed')
  await page.click('.next')
  await page.waitForFunction(()=>document.querySelector('.notes h2')?.textContent==='Ridge')
  assert(await page.isDisabled('.compare'))
  await page.click('.prev')
  await page.waitForFunction(()=>document.querySelector('.notes h2')?.textContent==='Lake')
  await page.click('.back')
  await page.getByRole('button',{name:'Grove',exact:true}).click()
  await page.waitForFunction(()=>document.querySelector('.gallery h1')?.textContent==='Grove')
  await page.click('.return')
  await restored(page,380)
  await page.close()
  for(const width of [320,390,820,1280]) {
    const check=await open(width)
    if(width===390) {
      await check.locator('.project').first().tap()
      await check.waitForSelector('.prints')
      await scroll(check,500)
      await check.locator('.print').nth(1).tap()
      await check.tap('.back')
      await restored(check,500)
      await check.tap('.return')
      await restored(check,0)
    }
    await check.locator('.leaf').first().click()
    await check.waitForSelector('.paper')
    await settle(check)
    await mark(check)
    await centers(check,width)
    await check.click('.cancel')
    await check.waitForSelector('.pin',{state:'detached'})
    assert.equal(cli('feedback').versions[0].annotations.length,0)
    await check.close()
  }
  const review=await open(390)
  await review.locator('.leaf').first().click()
  await review.click('.heart')
  await review.waitForSelector('.heart.active')
  await mark(review)
  await review.fill('.editor input','Lift the title')
  const pinRequest=review.waitForRequest(r=>r.url().endsWith('/review'))
  await review.click('.submit')
  await review.waitForSelector('.note')
  const retry=await review.request.post(url+'/review',{headers:{'X-Moonlight':'review'},data:(await pinRequest).postDataJSON()})
  assert.deepEqual(await retry.json(),{changed:false})
  await review.setViewportSize({width:1280,height:844})
  await settle(review)
  await anchored(review)
  await review.click('.compare')
  await review.waitForSelector('.pair')
  await settle(review)
  await anchored(review)
  assert.equal(await review.locator('.pair .pin').count(),1)
  const [current,prior]=cli('feedback').versions
  assert.equal(current.id,updated.versions[0].id)
  assert(current.favourite && !current.approved && current.annotations.length===1)
  assert(!prior.favourite && !prior.approved && prior.annotations.length===0)
  const note=current.annotations[0]
  assert.equal(note.text,'Lift the title')
  const handle=['handle',String(note.id),'Adjusted']
  assert(cli(...handle,'--dry-run').changed)
  assert(cli(...handle).changed)
  assert.equal(cli(...handle).changed,false)
  await review.click('.refresh')
  assert.match(await review.innerText('.response'),/Adjusted/)
  await stop()
  writeFileSync(join(cwd,'new.json'),captured(images[2]))
  cli('ingest','Atlas','--shot','Lake=new.json')
  rmSync(join(cwd,'new.json'))
  await start()
  await review.goto(url)
  await review.locator('.leaf').first().click()
  await review.waitForSelector('.notes')
  assert.equal(await review.locator('.pin,.heart.active').count(),0)
  await review.click('.compare')
  await review.waitForSelector('.pair .pin')
  assert.equal(await review.locator('.paper.active .pin').count(),0)
  await review.locator('.history').getByText('v2',{exact:true}).click()
  assert.match(await review.innerText('.response'),/Adjusted/)
  await review.click('.back')
  await review.getByRole('button',{name:'收藏',exact:true}).click()
  await review.click('.print')
  assert.match(await review.innerText('.response'),/Adjusted/)
  await review.close()
  const rendered=await (await import("./render.mjs")).render(browser,url,env.MOONLIGHT_DB,settle)
  const owned=await (await import("./owner.mjs")).owner({browser,url,cli,cwd,env,images,settle})
  writeFileSync('_build/renders/lightbox.json',
    JSON.stringify({kind:'lightbox.manifest',version:1,images:{...rendered,...owned}},null,2))
  console.log('Draft, retry, resize, comparison, feedback, acknowledgement and restart passed')
  await stop()
  await (await import("./delivery.mjs")).delivery({cwd,cli,env,start,stop,open,images})
  assert.deepEqual(errors,[])
  console.log('Packaged library, history, comparison, navigation and scroll passed')
} finally {
  await stop()
  await browser?.close()
  await fixture.close()
  rmSync(cwd,{recursive:true,force:true})
}
