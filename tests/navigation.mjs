// Every page of the library at its own URL: a copy opened at one, reload,
// back and forward land where they were; and what it moves over a slow link:
// the thumbnail first, the neighbours ahead, and next to nothing when idle.
import assert from 'node:assert/strict'
import {main,library,many} from './fixture.mjs'

const atlas='/#page=project/Atlas'

await main(import.meta,async t=>{
  await library(t)
  await t.start()
  const page=await t.open(1280)
  await page.waitForSelector('.entry')
  await navigation(page,t.browser)
  await switching(t)
  await idle(t)
  await rail(t)
  console.log('Journal, project, gallery and image URLs, reload, back and forward passed')
})

// Every original is held until released: an opened version shows its
// thumbnail meanwhile, and nothing else is fetched until its own arrived.
async function switching(t) {
  const page=await t.browser.newPage()
  page.setDefaultTimeout(10000)
  const asked=[]
  let release
  const released=new Promise(resolve=>{release=resolve})
  await page.route('**/image/*',async route=>{
    asked.push(new URL(route.request().url()).pathname)
    await released
    await route.continue()
  })
  await page.goto(t.url+atlas)
  await page.waitForFunction(()=>document.querySelectorAll('.print').length===3)
  const digests=await page.locator('.print img').evaluateAll(imgs=>imgs.map(i=>i.getAttribute('src').split('/').pop()))
  await page.locator('.print').first().click()
  await page.waitForFunction(digest=>{
    const img=document.querySelector('.paper img')
    return img?.currentSrc.endsWith('/thumb/'+digest) && img.complete && img.naturalWidth>0
  },digests[0])
  await page.waitForTimeout(200)
  assert.deepEqual(asked,['/image/'+digests[0]],'Only the opened original is asked for, and is still in flight')
  const size=()=>page.locator('.paper img').boundingBox()
  const before=await size()
  release()
  const shows=digest=>page.waitForFunction(src=>{
    const img=document.querySelector('.paper img')
    return img?.getAttribute('src')===src && img.complete && img.naturalWidth>0
  },'/image/'+digest)
  await shows(digests[0])
  assert.deepEqual(await size(),before,'The picture keeps its size as its original replaces the thumbnail')
  for(const end=Date.now()+5000;asked.length<3 && Date.now()<end;)await page.waitForTimeout(20)
  assert.deepEqual(asked.slice().sort(),digests.map(d=>'/image/'+d).sort(),'Next and previous are fetched ahead')
  await page.click('.next')
  await shows(digests[1])
  await page.close()
  console.log('Thumbnail before the original, next and previous fetched ahead passed')
}

// A project of 120 versions opened from its wall: the rail reads only the
// thumbnails near what it shows, and the rest as it is scrolled. Chromium
// reads a lazy image at most 2500 px ahead (its distance on a slow link), so
// the bound is the rows of 94 px in the rail's height and that.
async function rail(t) {
  const count=120
  await many(t,'Trail',count)
  const page=await t.open(1280)
  const asked=new Set()
  page.on('request',r=>{
    const path=new URL(r.url()).pathname
    if(path.startsWith('/thumb/'))asked.add(path)
  })
  // Waits until no thumbnail has been asked for in half a second.
  const quiet=async()=>{
    for(let before=-1;before!==asked.size;){
      before=asked.size
      await page.waitForTimeout(500)
    }
  }
  await page.goto(t.url+'/#page=project/Trail')
  await page.waitForFunction(n=>document.querySelectorAll('.print').length===n,count)
  await quiet()
  const wall=asked.size
  await page.locator('.print').nth(2).click()
  await page.waitForSelector('.rail')
  await quiet()
  const opened=asked.size-wall
  const height=await page.locator('.rail').evaluate(e=>e.clientHeight)
  const bound=Math.ceil((height+2500)/94)
  console.log('Opened one of',count,'versions:',opened,'thumbnails after the wall\'s',wall+', bound',bound)
  assert(wall+opened<count && opened<=bound,opened+' thumbnails, over '+bound)
  for(let top=0;top<count*94;top+=height){
    await page.locator('.rail').evaluate((e,top)=>{e.scrollTop=top},top)
    await page.waitForTimeout(50)
  }
  await page.waitForFunction(()=>[...document.querySelectorAll('.rail img')].every(i=>i.complete && i.naturalWidth>0))
  assert.equal(asked.size,count,'Scrolling the rail reads the rest')
  await page.close()
}

// Ten seconds of a project open with nothing changing, by the bytes of every
// answer as the network carried them, headers among them.
async function idle(t) {
  const page=await t.browser.newPage()
  await page.goto(t.url+atlas)
  await page.waitForFunction(()=>document.querySelectorAll('.print').length===3)
  await page.waitForTimeout(3000)
  const network=await page.context().newCDPSession(page)
  let received=0,polls=0
  network.on('Network.loadingFinished',e=>{received+=e.encodedDataLength;polls++})
  await network.send('Network.enable')
  await page.waitForTimeout(10000)
  await page.close()
  console.log('Idle project, 10 s:',polls,'answers,',received,'bytes')
  assert(polls>=8,'The page still polls')
  assert(received<10000,received+' bytes')
}

async function navigation(page,browser) {
  const today=page.url()
  await page.locator('.leaf').first().click()
  await page.waitForSelector('.paper')
  const lake=page.url()
  await page.click('.back')
  await page.getByRole('button',{name:'项目',exact:true}).click()
  await page.getByText('所有项目',{exact:true}).waitFor()
  const projects=page.url()
  assert.equal(new Set([today,lake,projects]).size,3,'Journal, image and projects need distinct URLs')
  const copy=await browser.newPage()
  copy.setDefaultTimeout(5000)
  await copy.goto(lake)
  assert.equal(await copy.innerText('.notes h2'),'Lake')
  assert.equal(await copy.innerText('.history .active'),'v2')
  await copy.locator('.history').getByText('v1').click()
  assert.notEqual(copy.url(),lake)
  await copy.reload()
  assert.equal(await copy.innerText('.history .active'),'v1')
  await copy.goBack()
  await copy.getByText('v2',{exact:true}).and(copy.locator('.history .active')).waitFor()
  assert.equal(copy.url(),lake)
  await copy.goForward()
  await copy.getByText('v1',{exact:true}).and(copy.locator('.history .active')).waitFor()
  await copy.close()

  await page.reload()
  await page.getByText('所有项目',{exact:true}).waitFor()
  await page.locator('.project').first().click()
  const gallery=page.url()
  assert.notEqual(gallery,projects)
  await page.locator('.print').first().click()
  const first=page.url()
  await page.locator('.thumb').nth(1).click()
  const second=page.url()
  assert.equal(new Set([gallery,first,second]).size,3)
  await page.reload()
  assert.equal(await page.innerText('.notes h2'),'Ridge')
  await page.click('.prev')
  assert.equal(page.url(),first)
  await page.click('.next')
  assert.equal(page.url(),second)
  // ← and → step as the buttons do; typed into a note, they stay in it.
  const at=url=>page.waitForFunction(u=>location.href===u,url)
  await page.keyboard.press('ArrowLeft')
  await at(first)
  await page.keyboard.press('ArrowRight')
  await at(second)
  await page.click('.add')
  await page.focus('.editor input')
  await page.keyboard.press('ArrowLeft')
  await page.waitForTimeout(300)
  assert.equal(page.url(),second)
  assert.equal(await page.innerText('.notes h2'),'Ridge')
  await page.click('.cancel')
  await page.click('.back')
  assert.equal(page.url(),gallery)
  await page.reload()
  assert.equal(await page.innerText('.gallery h1'),'Atlas')
  await page.click('.return')
  assert.equal(page.url(),projects)
  await page.click('.brand')
  await page.getByText('今日手记',{exact:true}).waitFor()
  assert.equal(page.url(),today)
}
