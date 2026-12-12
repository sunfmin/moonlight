import {chromium} from 'playwright-core'
import {execFileSync,spawn} from 'node:child_process'
import {once} from 'node:events'
import {mkdtempSync,rmSync,writeFileSync,copyFileSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {createHash} from 'node:crypto'
import assert from 'node:assert/strict'
import {screenshot} from './fixture.mjs'

const cwd = mkdtempSync(join(tmpdir(),'moonlight-'))
const exe = join(cwd,'moonlight')
copyFileSync(process.argv[2],exe)
const env = {...process.env,MOONLIGHT_DB:join(cwd,'reviews.db')}
function cli(...args) {
  return JSON.parse(execFileSync(exe,args,{cwd,env,encoding:'utf8',timeout:15000}))
}
let server, browser, url
async function stop() {
  if (!server || server.exitCode!==null || server.signalCode) return
  const ended = once(server,'exit')
  server.kill('SIGTERM')
  await ended
}
async function start() {
  server=spawn(exe,['serve','--port','0'],{cwd,env,stdio:['ignore','pipe','inherit']})
  const [data]=await once(server.stdout,'data',{signal:AbortSignal.timeout(10000)})
  url=JSON.parse(data).url
  assert.match(url,/^http:\/\/127\.0\.0\.1:\d+$/)
}
const errors=[]
async function open(width) {
  const page=await browser.newPage({viewport:{width,height:844},hasTouch:width<1000,
    deviceScaleFactor:1,colorScheme:'light',reducedMotion:'reduce'})
  page.setDefaultTimeout(4000)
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
  browser=await chromium.launch({channel:'chrome'})
  await start()
  const page=await open(1280)
  await page.waitForSelector('.empty code')
  const images=[]
  for(let i=0;i<4;i++) {
    const bytes=await screenshot(page,i)
    images.push(bytes)
    writeFileSync(join(cwd,i+'.png'),bytes)
  }
  for(const project of ['Delta','Summit','Coast','Grove']) {
    cli('ingest',project,'--shot','Lake=0.png','--shot','Ridge=1.png')
  }
  const batch=['ingest','Atlas','--shot','Lake=0.png','--shot','Ridge=1.png','--shot','Valley=2.png']
  const first=cli(...batch)
  assert.equal(first.versions[0].digest,createHash('sha256').update(images[0]).digest('hex'))
  assert.equal(cli(...batch).changed,false)
  const updated=cli('ingest','Atlas','--shot','Lake=3.png')
  assert.equal(updated.versions[0].revision,2)
  for(let i=0;i<4;i++)rmSync(join(cwd,i+'.png'))
  await page.reload()
  await page.waitForSelector('.entry')
  assert.equal(await page.locator('.entry').count(),6)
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
  assert.equal(await page.innerText('.notes h2'),'Ridge')
  assert(await page.isDisabled('.compare'))
  await page.click('.prev')
  assert.equal(await page.innerText('.notes h2'),'Lake')
  await page.click('.back')
  await page.getByRole('button',{name:'Grove',exact:true}).click()
  await page.waitForSelector('.gallery h1')
  await page.click('.return')
  await restored(page,380)
  await page.close()
  assert.deepEqual(errors,[])
  console.log('Packaged library, history, comparison, navigation and scroll passed')
} finally {
  await stop()
  await browser?.close()
  rmSync(cwd,{recursive:true,force:true})
}
