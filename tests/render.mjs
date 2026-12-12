import {DatabaseSync} from 'node:sqlite'
import {mkdirSync,rmSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {mark} from './checks.mjs'

// Image decoding and layout can finish before Chrome paints the new frame.
// Establish a stable paint first, then check a fresh pair without retries.
async function stableRender(page,name) {
  await page.mouse.move(0,0)
  await page.evaluate(()=>document.fonts.ready.then(()=>{}))
  const shot=()=>page.screenshot({animations:'disabled',caret:'hide'})
  function unstable(reason,a,b) {
    writeFileSync('_build/first-'+name,a)
    writeFileSync('_build/second-'+name,b)
    assert.fail(reason+name)
  }
  const deadline=performance.now()+5000
  let previous=await shot()
  for (;;) {
    const current=await shot()
    if(previous.equals(current)) break
    if(performance.now()>=deadline) unstable('Paint did not settle for ',previous,current)
    previous=current
  }
  const first=await shot()
  const second=await shot()
  if(!first.equals(second)) unstable('Unstable ',first,second)
  return first
}

export async function render(browser,url,file,settle) {
  // Only the disposable acceptance store, after the real-time CLI checks.
  const db=new DatabaseSync(file)
  db.exec("UPDATE submissions SET submitted=strftime('%Y-%m-%dT%H:%M:%fZ','2026-01-15 08:00:00',id||' hours')")
  db.close()
  const dir='_build/renders'
  rmSync(dir,{recursive:true,force:true})
  mkdirSync(dir,{recursive:true})
  const images={}
  for (const [width,appearance] of [[1280,'light'],[390,'dark']]) {
    const touch=width===390
    const page=await browser.newPage({viewport:{width,height:844},timezoneId:'UTC',locale:'zh-CN',
      hasTouch:touch,colorScheme:appearance,reducedMotion:'reduce',deviceScaleFactor:1})
    page.setDefaultTimeout(5000)
    await page.clock.setFixedTime(new Date('2026-01-15T17:00:00Z'))
    await page.goto(url)
    async function capture(screen,state) {
      await settle(page)
      assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),screen)
      const variants={language:'zh-Hans',width:touch?'narrow':'wide',appearance,input:touch?'touch':'mouse'}
      const name=[screen,state,width,appearance].join('-')+'.png'
      writeFileSync(dir+'/'+name,await stableRender(page,name))
      images[name]={screen,state,variants,scale:1}
    }
    await page.waitForSelector('.entry')
    await capture('journal','today')
    await page.getByRole('button',{name:'项目',exact:true}).click()
    await page.waitForFunction(()=>document.querySelector('.date strong')?.textContent==='所有项目')
    await capture('journal','projects')
    await page.locator('.project').first().click()
    await page.waitForSelector('.gallery')
    await capture('gallery','latest')
    await page.locator('.print').nth(1).click()
    await page.waitForSelector('.paper')
    await capture('studio','first')
    await page.click('.prev')
    await page.waitForSelector('.compare:enabled')
    await page.click('.compare')
    await page.waitForSelector('.pair')
    await capture('studio','comparison')
    await page.click('.compare')
    await page.waitForSelector('.pair',{state:'detached'})
    await settle(page)
    await mark(page)
    await capture('studio','draft')
    await page.click('.cancel')
    await page.click('.back')
    await page.getByRole('button',{name:'收藏',exact:true}).click()
    await page.waitForSelector('.print')
    await capture('gallery','favourites')
    await page.click('.print')
    await page.waitForSelector('.response')
    await capture('studio','handled')
    await page.clock.setFixedTime(new Date('2026-01-16T10:00:00Z'))
    await page.reload()
    await page.waitForSelector('.empty h2')
    await capture('journal','empty')
    await page.close()
  }
  writeFileSync(dir+'/lightbox.json',JSON.stringify({kind:'lightbox.manifest',version:1,images},null,2))
  console.log('Stable synthetic renders',Object.keys(images).length)
}
