// The library in the packaged browser: ingest by the CLI, the gallery and
// studio, scroll kept across pages, a draft at each width, a pin, its
// retry and its answer, and a restart with a new version.
import {createHash} from 'node:crypto'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {startRegistered} from 'moonlight-protocol/conformance/registry.mjs'
import {centers,mark,anchored} from './checks.mjs'
import {main,library,ingest,captured,settle,shooter,publish} from './fixture.mjs'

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
// Waits until an opened project shows its `count` prints: its cover comes
// first, the others when its own read answers (ADR 0011).
async function opened(page,count) {
  await page.waitForFunction(n=>document.querySelectorAll('.print').length===n,count)
}

await main(import.meta,async t=>{
  const {cli,open}=t
  await t.start()
  const page=await open(1280)
  await page.waitForSelector('.empty code')
  const {first,again,updated}=await library(t)
  assert.equal(first.versions[0].digest,createHash('sha256').update(t.images[0]).digest('hex'))
  assert.equal(again.changed,false)
  assert.equal(updated.versions[0].revision,2)
  await page.reload()
  if(process.env.MOONLIGHT_TEST_REX) await (await import('./rex.mjs')).throughRex(t.browser,t.url)
  await page.waitForSelector('.entry')
  // One entry per project, its cover the latest submission's first version.
  assert.equal(await page.locator('.entry').count(),5)
  await scroll(page,380)
  await page.locator('.project',{hasText:'Atlas'}).click()
  await opened(page,3)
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
      await opened(check,3)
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
  const retry=await review.request.post(t.url+'/review',{headers:{'X-Moonlight':'review'},data:(await pinRequest).postDataJSON()})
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
  await t.stop()
  ingest(t,'Atlas',{'Lake=new.json':captured(t.images[2])})
  await t.start()
  await review.goto(t.url)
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
  console.log('Packaged library, history, comparison, scroll, draft, retry, resize, feedback, acknowledgement and restart passed')
  await unanswered(t)
  await entered(t)
  await t.stop()
  await unconnected(t)
})

// A serve with no provider says so on 现场, before any passkey ceremony,
// and offers no sign-in that cannot succeed; one that starts and registers
// turns the open page into the sign-in, and one that stops turns it back.
async function unconnected(t) {
  await t.start({provider:false})
  const page=await t.open(1280)
  await page.getByRole('button',{name:'现场',exact:true}).click()
  await page.waitForSelector('.live .unconnected')
  const said=await page.innerText('.live')
  for(const words of [/没有接 App/,/--provider http:\/\/127\.0\.0\.1:PORT/,/tide-xcode live <dir>/])assert.match(said,words)
  assert.equal(await page.locator('.live .start').count(),0)
  const images={}
  await shooter(page,{images,touch:false,width:1280,appearance:'light'})('live','unconnected')
  await page.setViewportSize({width:390,height:844})
  await shooter(page,{images,touch:true,width:390,appearance:'light'})('live','unconnected')
  publish(images)
  const fixture=await startRegistered(`"${process.execPath}" "${resolve('node_modules/moonlight-protocol/conformance/run.mjs')}" --serve 0`,t.env.XDG_STATE_HOME)
  try {
    await page.waitForSelector('.live .start:not([disabled])')
    await fixture.stop()
    await page.waitForSelector('.live .unconnected')
  } finally {fixture.end()}
  await page.close()
  console.log('No provider said on the live page, with no sign-in, passed')
}

// 现场 polls however it is entered: its sign-in is enabled after a reload on
// it, and after the browser's back into it, with no press of 现场.
async function entered(t) {
  const page=await t.open(1280)
  const ready=()=>page.waitForSelector('.live .start:not([disabled])')
  await page.getByRole('button',{name:'现场',exact:true}).click()
  await ready()
  await page.reload()
  await ready()
  // A reload on another page forgets what the polls had answered, so only a
  // new poll can enable the sign-in.
  await page.locator('.brand').click()
  await page.waitForFunction(()=>!location.hash)
  await page.reload()
  await page.waitForSelector('.entry')
  await page.evaluate(()=>{window.kept=true})
  await page.goBack()
  await ready()
  assert.equal(await page.evaluate(()=>window.kept),true,'back stayed in the document')
  await page.close()
  console.log('The live page polling after a reload and by history passed')
}

// A sign-in route that does not answer is named with its status, never
// taken for the owner's passkey failing.
async function unanswered(t) {
  const page=await t.open(1280)
  await page.route(u=>u.pathname==='/owner',route=>route.request().method()==='GET'
    ?route.fulfill({json:{owner:{key:'k'}}}):route.continue())
  await page.route(u=>u.pathname==='/owner/nonce',route=>route.fulfill({status:404,body:''}))
  await page.goto(t.url.replace('127.0.0.1','localhost'))
  await page.getByRole('button',{name:'现场',exact:true}).click()
  await page.waitForSelector('.live .start:not([disabled])')
  await page.click('.live .start')
  await page.waitForSelector('.live .status')
  const said=await page.innerText('.live .status')
  assert.match(said,/\/owner\/nonce 没有应答（HTTP 404）/)
  assert.doesNotMatch(said,/主人验证失败/)
  await page.close()
  console.log('A sign-in route answering 404 named, not taken for the passkey, passed')
}
