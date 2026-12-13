import {DatabaseSync} from 'node:sqlite'
import {mkdirSync,rmSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {mark} from './checks.mjs'

// Writes a stable picture of `page` as `screen` in `state`, and records it
// in `images`, the lightbox manifest's.
export function shooter(page,{dir,images,settle,touch,width,appearance}) {
  return async function capture(screen,state) {
    await page.mouse.move(0,0)
    await settle(page)
    // Names what sticks out past the viewport, when anything does.
    const wide=await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth?'':
      [...document.querySelectorAll('*')].filter(e=>e.getBoundingClientRect().right>innerWidth)
        .map(e=>e.tagName+'.'+e.className).slice(-5).join(' '))
    assert.equal(wide,'',screen)
    const variants={language:'zh-Hans',width:touch?'narrow':'wide',appearance,input:touch?'touch':'mouse'}
    const name=[screen,state,width,appearance].join('-')+'.png'
    const options={animations:'disabled',caret:'hide'}
    // The picture is settled when two shots in a row are equal: under load a
    // late repaint (a fresh draft's) can land between two shots, so the page
    // is shot again until it holds still, within a bound. The first unequal
    // pair is kept, and named, for what moved.
    const since=Date.now()
    let first=await page.screenshot(options)
    for(let shots=2;;shots++) {
      await settle(page)
      const second=await page.screenshot(options)
      if(first.equals(second))break
      if(shots===2) {
        writeFileSync('_build/first-'+name,first)
        writeFileSync('_build/second-'+name,second)
        console.error('Unsettled '+name+': _build/first-'+name+' and _build/second-'+name+' differ, shooting again')
      }
      if(Date.now()-since>10000)assert.fail('Unstable '+name+' after '+shots+' shots in '+(Date.now()-since)+' ms')
      first=second
    }
    writeFileSync(dir+'/'+name,first)
    images[name]={screen,state,variants,scale:1}
  }
}

export async function render(browser,url,file,settle) {
  // Only the disposable acceptance store, after the real-time CLI checks.
  const db=new DatabaseSync(file)
  db.exec("UPDATE submissions SET submitted=strftime('%Y-%m-%dT%H:%M:%fZ','2026-01-15 08:00:00',id||' hours')")
  // Fixed receipt history in the disposable store, with an empty tracker PATH.
  db.exec(`
    INSERT INTO bindings VALUES ('Atlas','atlas');
    UPDATE sources SET mode='manual',reason='' WHERE project='Atlas';
    INSERT INTO annotations(version,x,y,body,token) SELECT version,.6,.25,'Increase contrast','second' FROM annotations WHERE id=1;
    INSERT INTO annotations(version,x,y,body,token) SELECT id,.25,.3,'Tighten spacing','third' FROM history WHERE project='Grove' LIMIT 1;
    UPDATE annotations SET saved=strftime('%Y-%m-%dT%H:%M:%fZ','2026-01-15 16:30:00',id||' minutes');
    INSERT INTO deliveries(annotation,checkout,issue,action,progress,worker) VALUES
      (1,'atlas',5,'created','working','worker-7'), (2,'atlas',5,'appended','working','worker-7');
    INSERT INTO deliveries(annotation,checkout,failure) VALUES (3,'grove','Factorium 命令不可用或超时');
    CREATE TRIGGER confirm AFTER UPDATE OF attempt ON deliveries WHEN new.annotation=3 BEGIN
      UPDATE deliveries SET issue=8,action='created' WHERE annotation=3;
    END;
    UPDATE events SET at='2026-01-15T16:57:00Z';
    INSERT INTO events VALUES (1,'created','atlas #5','2026-01-15T16:31:10Z'),
      (2,'appended','atlas #5','2026-01-15T16:32:05Z'),(1,'working','worker-7','2026-01-15T16:45:00Z');
  `)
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
    const capture=shooter(page,{dir,images,settle,touch,width,appearance})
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
    assert.equal(await page.innerText('.destination'),'Factorium · atlas')
    await capture('studio','draft')
    await page.click('.cancel')
    await page.click('.back')
    await page.getByRole('button',{name:'收藏',exact:true}).click()
    await page.waitForSelector('.print')
    await capture('gallery','favourites')
    await page.click('.print')
    await page.waitForSelector('.response')
    await capture('studio','handled')
    const favourite=page.url()
    await page.reload()
    assert.equal(await page.innerText('.history .active'),'v2')
    assert.match(await page.innerText('.back'),/收藏/)
    await page.click('.back')
    await page.click('.feedback')
    await page.waitForSelector('.feedback-row')
    await capture('feedback','all')
    const feedback=page.url()
    await page.locator('.filters').getByText('投递失败').click()
    await page.waitForSelector('.failure')
    await capture('feedback','failed')
    await page.locator('.filters').getByText('处理中').click()
    await page.waitForSelector('.ticket')
    await capture('feedback','working')
    await page.click('.ticket')
    await page.waitForSelector('dialog[open]')
    await capture('details','review')
    await page.click('.close')
    await page.locator('.filters').getByText('已完成').click()
    await page.waitForSelector('.response')
    await capture('feedback','answered')
    await page.click('.original')
    await page.waitForSelector('.note.active')
    await capture('studio','receipt')
    await page.clock.setFixedTime(new Date('2026-01-16T10:00:00Z'))
    const receipt=page.url()
    assert.equal(new Set([favourite,receipt,feedback,url+'/']).size,4)
    const shared=await browser.newPage({viewport:page.viewportSize()})
    await shared.goto(receipt)
    await shared.waitForSelector('.note.active:focus',{timeout:5000})
    assert.match(await shared.innerText('.note.active'),/Lift the title/)
    await shared.close()
    await page.reload()
    assert.equal(await page.innerText('.history .active'),'v2')
    await page.click('.back')
    assert.equal(await page.innerText('.filters .active'),'已完成')
    assert.notEqual(page.url(),feedback)
    await page.click('.brand')
    await page.waitForSelector('.empty h2')
    await capture('journal','empty')
    await page.click('.feedback')
    await page.locator('.filters').getByText('全部').click()
    await page.locator('.feedback-row').filter({hasText:'Grove'}).locator('.original').click()
    await page.click('.retry')
    await page.waitForSelector('.toast')
    if(touch)assert(await page.evaluate(()=>
      document.querySelector('.add').getBoundingClientRect().bottom <=
      document.querySelector('.toast').getBoundingClientRect().top
    ),'The receipt leaves the next annotation control visible')
    await capture('studio','confirmation')
    await page.close()
    const reset=new DatabaseSync(file)
    reset.exec("UPDATE deliveries SET issue=0,action='',failure='Factorium 命令不可用或超时' WHERE annotation=3")
    reset.close()
  }
  console.log('Stable synthetic renders',Object.keys(images).length)
  return images
}
