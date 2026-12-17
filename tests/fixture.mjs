// The acceptance fixture: each scenario's stage (its own copy of the
// program, store, tracker, reference provider, server and browser), the
// named store states a scenario starts from, and the pictures it keeps.
// The states are built through the CLI and HTTP; the few writes neither
// offers (fixed times, fake receipts, a schema of old) are here and only
// here, so a migration that moves a column breaks this file alone.
import {chromium} from 'playwright-core'
import {startReferenceProvider} from 'moonlight-protocol/conformance/provider.mjs'
import {register,registryDirectory} from 'moonlight-protocol/conformance/registry.mjs'
import {execFileSync,spawn} from 'node:child_process'
import {once} from 'node:events'
import http from 'node:http'
import {createHash} from 'node:crypto'
import {DatabaseSync} from 'node:sqlite'
import {copyFileSync,existsSync,mkdirSync,mkdtempSync,readFileSync,rmSync,writeFileSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import assert from 'node:assert/strict'

// The reference provider on `hosts`: by default an iPhone's, an iPad's and a Mac's.
export async function provider(port=0,options={}) {
  return startReferenceProvider({port,...options})
}

// The reference provider as the app `project`, on `hosts`, registered under
// `state`: the reference names one app alone, so a server before it answers
// New Session with this one. `scenes`, each [id, title], are the scenes it
// lists, each drawn as the reference draws its only one.
export async function registeredApp(project,hosts,state,scenes=[['moonlight.conformance','Conformance']]) {
  const behind=await provider(0,{hosts})
  const only='"scenario":"moonlight.conformance"',shown=new Map()
  const app={project,origin:`https://example.invalid/${project}.git`,root:''}
  // One command at a time, as a provider answers: a state read during a
  // select would name the new scene at the old one's generation.
  let turn=Promise.resolve()
  const server=http.createServer((req,res)=>{turn=turn.then(()=>answer(req,res)).catch(()=>res.destroy())})
  const answer=async (req,res)=>{
    const chunks=[]
    for await(const chunk of req)chunks.push(chunk)
    const id=req.url.split('/')[2]
    let body=chunks.length?Buffer.concat(chunks).toString():undefined
    const asked=body&&JSON.parse(body).scenario
    if(scenes.some(([scene])=>scene===asked)) {
      shown.set(id,asked)
      body=JSON.stringify({...JSON.parse(body),scenario:'moonlight.conformance'})
    }
    const r=await fetch(behind.url+req.url,{method:req.method,headers:{'content-type':'application/json'},body})
    const json=JSON.parse((await r.text()).replaceAll(only,`"scenario":"${shown.get(id)??scenes[0][0]}"`))
    if(json.value?.scenarios)json.value.scenarios=scenes.map(([id,title])=>({...json.value.scenarios[0],id,title}))
    if(json.value?.capabilities)json.value.capabilities['moonlight:app']=app
    res.writeHead(r.status,{'content-type':'application/json'}).end(JSON.stringify(json))
  }
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  const url=`http://127.0.0.1:${server.address().port}`
  const {value:status}=await (await fetch(url+'/status')).json()
  const unregister=register({url,pid:process.pid,profile:status['moonlight:profiles'][0],provider:status['moonlight:provider'],
    runtimes:status['moonlight:runtimes'],app,started:new Date().toISOString()},registryDirectory({XDG_STATE_HOME:state}))
  return {url,close:async()=>{
    unregister()
    server.closeAllConnections()
    server.close()
    await behind.close()
  }}
}

// Runs `scenario` on a stage of its own when its file is the one node was
// started with: `node tests/<scenario>.mjs <exe>`.
export async function main(meta,scenario,options) {
  if(meta.url!==`file://${process.argv[1]}`)return
  const t=await stage(process.argv[2],options)
  try {
    await scenario(t)
    assert.deepEqual(t.errors,[])
  } finally {
    await t.close()
  }
}

// A disposable directory holding a copy of the program at `program`, its
// store `db` and an empty tracker, with nothing else on PATH; servers on
// the reference provider; and one headless Chromium.
export async function stage(program,{db='reviews.db'}={}) {
  const cwd=mkdtempSync(join(tmpdir(),'moonlight-'))
  const exe=join(cwd,'moonlight')
  copyFileSync(program,exe)
  const env={...process.env,PATH:cwd,FACTORIUM_DB:join(cwd,'tracker.json'),MOONLIGHT_DB:join(cwd,db),XDG_STATE_HOME:join(cwd,'state')}
  const cli=(...args)=>JSON.parse(execFileSync(exe,args,{cwd,env,encoding:'utf8',timeout:15000}))
  const scenes=await provider()
  const browser=await chromium.launch({
    // Keep scaled PNG edges identical across full and partial tile repaints.
    args:['--disable-gpu','--disable-gpu-rasterization']
  })
  const servers=[]
  const errors=[]
  const t={cwd,exe,env,cli,browser,scenes,errors,url:'',images:[]}
  // `provider:false` starts it as the owner may, with no app connected: it
  // finds those registered under the stage's `cwd`, never this host's.
  t.start=async({provider=true}={})=>{
    const server=spawn(exe,['serve','--port','0',...(provider?['--provider',scenes.url]:[])],{cwd,env,stdio:['ignore','pipe','inherit']})
    servers.push(server)
    const [data]=await once(server.stdout,'data',{signal:AbortSignal.timeout(10000)})
    t.url=JSON.parse(data).url
    assert.match(t.url,/^http:\/\/localhost:\d+$/)
  }
  t.stop=async()=>{
    for(const server of servers.splice(0)){
      if(server.exitCode!==null || server.signalCode)continue
      const ended=once(server,'exit')
      server.kill('SIGTERM')
      await ended
    }
  }
  t.open=async width=>{
    const page=await browser.newPage({viewport:{width,height:844},hasTouch:width<1000,
      deviceScaleFactor:1,colorScheme:'light',reducedMotion:'reduce'})
    page.setDefaultTimeout(10000)
    page.on('pageerror',e=>errors.push(e.message))
    page.on('console',m=>{if(m.type()==='error') console.error(m.text())})
    await page.goto(t.url)
    return page
  }
  t.close=async()=>{
    await t.stop()
    await browser.close()
    await scenes.close()
    rmSync(cwd,{recursive:true,force:true})
  }
  return t
}

// Gives `page` the owner's passkey: Chromium's virtual authenticator.
export async function passkey(page) {
  const cdp=await page.context().newCDPSession(page)
  await cdp.send('WebAuthn.enable')
  await cdp.send('WebAuthn.addVirtualAuthenticator',{options:{protocol:'ctap2',transport:'internal',
    hasResidentKey:true,hasUserVerification:true,isUserVerified:true,automaticPresenceSimulation:true}})
  return cdp
}

// Waits until each version opened on `page` shows its original in place of
// its thumbnail, the images are decoded and two frames have painted.
export async function settle(page) {
  await page.evaluate(async()=>{
    // A decode rejects when the page swaps the image's source under it (the
    // studio reuses its <img>s); it is then the new source that must decode.
    // One whose source stayed and still fails is a broken image, and throws.
    for (;;) {
      if (document.querySelector('.paper img[srcset]')) {
        await new Promise(resolve=>setTimeout(resolve,20))
        continue
      }
      const images=[...document.images],sources=images.map(img=>img.src)
      try {
        await Promise.all(images.map(img=>img.decode()))
        break
      } catch (e) {
        const now=[...document.images]
        if (now.length===images.length&&now.every((img,i)=>img===images[i]&&img.src===sources[i])) throw e
      }
    }
    await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(()=>resolve())))
  })
}

// Posts one review edit, as the studio does, to the running server.
export async function review(t,edit) {
  const r=await fetch(t.url+'/review',{method:'POST',
    headers:{'X-Moonlight':'review','content-type':'application/json'},body:JSON.stringify(edit)})
  assert.equal(r.status,200,await r.clone().text())
  return r.json()
}

// Ingests `shots` into `project`: each key a `--shot`, `screen=file`, the
// file written with its value, PNG or capture, and removed after.
export function ingest(t,project,shots) {
  const files=Object.keys(shots).map(shot=>shot.slice(shot.indexOf('=')+1))
  Object.values(shots).forEach((bytes,i)=>writeFileSync(join(t.cwd,files[i]),bytes))
  try {
    return t.cli('ingest',project,...Object.keys(shots).flatMap(shot=>['--shot',shot]))
  } finally {for(const file of files)rmSync(join(t.cwd,file))}
}

// Draws the four trail logs, `t.images`, in the stage's browser.
export async function draw(t) {
  const page=await t.browser.newPage({viewport:{width:1280,height:844},deviceScaleFactor:1})
  for(let i=0;i<4;i++)t.images.push(await screenshot(page,i))
  await page.close()
}

// Ingests `count` screens of their own, S1 on, into `project` in one batch.
export async function many(t,project,count) {
  const page=await t.browser.newPage()
  const shots={}
  for(let i=0;i<count;i++)shots[`S${i+1}=${i}.png`]=await screenshot(page,i)
  await page.close()
  return ingest(t,project,shots)
}

// The library: Delta, Summit, Coast and Grove each hold Lake and Ridge as
// PNGs, and Atlas Lake, Ridge and Valley as the iPhone captured them, its
// Lake then replaced: v2, from the trail logs. Answers each ingest's receipt.
export async function library(t) {
  await draw(t)
  const [a,b,c,d]=t.images
  for(const project of ['Delta','Summit','Coast','Grove'])ingest(t,project,{'Lake=0.png':a,'Ridge=1.png':b})
  const batch={'Lake=0.json':captured(a),'Ridge=1.json':captured(b),'Valley=2.json':captured(c)}
  const first=ingest(t,'Atlas',batch)
  const again=ingest(t,'Atlas',batch)
  const updated=ingest(t,'Atlas',{'Lake=3.json':captured(d)})
  return {first,again,updated}
}

// Where the studio's pin lands on Atlas Lake v2 at 390 wide: 34% across
// and 59% down the picture, as checks.mjs's `mark` taps it.
const LIFT={x:0.34138785625774476,y:0.5899657465242797}

// The library reviewed: Atlas Lake v2 a favourite, pinned "Lift the title"
// and answered "Adjusted"; then a new Lake, v3, ingested. The server is
// stopped after.
export async function reviewed(t) {
  const receipts=await library(t)
  const lake=receipts.updated.versions[0].id
  await t.start()
  await review(t,['Favourite',lake,true])
  await review(t,['Pin',lake,LIFT.x,LIFT.y,'Lift the title','lift'])
  t.cli('handle','1','Adjusted')
  await t.stop()
  ingest(t,'Atlas',{'Lake=new.json':captured(t.images[2])})
  return receipts
}

// Gives every submission a fixed time, an hour apart by id from 08:00 on
// 2026-01-15, and every verdict and request one a minute apart from 16:00
// in the order they were made, so the pictures stay the same run to run.
// A verdict's time is only shown and set against its subject's requests
// (review's `standing`): kept in order and before any made after, the
// times decide nothing a reload of the real ones would not.
export function pinTimes(t) {
  const made=`WITH made AS (SELECT kind,id,ROW_NUMBER() OVER (ORDER BY at,kind,id) n
    FROM (SELECT 'request' kind,id,at FROM requests UNION ALL SELECT 'verdict',id,at FROM verdicts))`
  const at=kind=>`strftime('%Y-%m-%dT%H:%M:%fZ','2026-01-15 16:00:00',
    (SELECT n FROM made WHERE kind='${kind}' AND made.id=${kind}s.id)||' minutes')`
  sql(t,`UPDATE submissions SET submitted=strftime('%Y-%m-%dT%H:%M:%fZ','2026-01-15 08:00:00',id||' hours');
    ${made} UPDATE verdicts SET at=${at('verdict')};
    ${made} UPDATE requests SET at=${at('request')};`)
}

// The reviewed library with the receipt history render.mjs pictures: two
// more notes, Atlas bound to atlas by hand, fixed times, receipts of a
// worker on atlas #5, and a failed delivery for Grove's note that its next
// retry turns into issue #8, with no tracker on PATH. `refail` puts that
// failure back.
export async function rendered(t) {
  const receipts=await reviewed(t)
  pinTimes(t)
  await t.start()
  const lake=receipts.updated.versions[0].id
  const grove=t.cli('feedback').versions.find(v=>v.project==='Grove').id
  await review(t,['Pin',lake,.6,.25,'Increase contrast','second'])
  await review(t,['Pin',grove,.25,.3,'Tighten spacing','third'])
  await t.stop()
  t.cli('bind','Atlas','atlas')
  sql(t,`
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
  return receipts
}

// Grove's note's delivery failed again, as `rendered` left it.
export function refail(t) {
  sql(t,"UPDATE deliveries SET issue=0,action='',failure='Factorium 命令不可用或超时' WHERE annotation=3")
}

// Points `project`'s source repository at `root`, which no CLI sets for a
// project bound by hand.
export function sourceRoot(t,project,root) {
  sql(t,'UPDATE sources SET root=? WHERE project=?',root,project)
}

// Makes every receipt of a delivery fail to commit, as if the server
// stopped between the tracker's answer and the store's, until the function
// it answers is called.
export function loseReceipts(t) {
  sql(t,"CREATE TRIGGER interrupt BEFORE UPDATE OF issue ON deliveries BEGIN SELECT RAISE(ABORT,'lost receipt'); END")
  return ()=>sql(t,'DROP TRIGGER interrupt')
}

// Takes the store back to the schema of version 3, undoing each migration
// after it, with a note of that time. Its images stay files beside it: a store of
// then with image rows is refused, never converted (ADR 0011).
export function schema3(t) {
  sql(t,`CREATE TABLE images (digest TEXT PRIMARY KEY, png BLOB NOT NULL);
    DROP TABLE entries; DROP TABLE discussions;
    ALTER TABLE annotations DROP COLUMN width; ALTER TABLE annotations DROP COLUMN height;
    ALTER TABLE versions DROP COLUMN target; ALTER TABLE versions DROP COLUMN eligibility;
    DROP TABLE pending; DROP TABLE withdrawals; DROP TABLE retirements;
    DROP TABLE requests; DROP TABLE verdicts; DROP TABLE owners;
    ALTER TABLE versions DROP COLUMN scenario; ALTER TABLE versions DROP COLUMN variant;
    ALTER TABLE versions DROP COLUMN source; ALTER TABLE versions DROP COLUMN provenance;
    DROP TABLE sources; ALTER TABLE deliveries DROP COLUMN origin;
    PRAGMA user_version=3;
    INSERT INTO annotations(version,x,y,body,token) VALUES(1,.1,.4,'old','old');`)
}

// The SceneState a version was captured at, which no answer carries whole:
// `feedback` gives only its observation.
export function provenance(t,version) {
  const db=new DatabaseSync(t.env.MOONLIGHT_DB,{readOnly:true})
  try {
    return JSON.parse(db.prepare('SELECT provenance FROM versions WHERE id=?').get(version).provenance)
  } finally {db.close()}
}

// Runs `query`, with `params` when it is one statement, on the stage's store,
// waiting while a running server holds its write lock (else "database is
// locked", seen 1 in 40 runs of owner.mjs).
function sql(t,query,...params) {
  const db=new DatabaseSync(t.env.MOONLIGHT_DB,{timeout:10000})
  try {
    if(params.length)db.prepare(query).run(...params)
    else db.exec(query)
  } finally {db.close()}
}

const RENDERS='_build/renders'

// Writes a stable picture of `page` as `screen` in `state` under
// _build/renders, and records it in `images`, for `publish`.
export function shooter(page,{images,touch,width,appearance}) {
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
    // late repaint (a fresh draft's, a polled verdict's) can land between two
    // shots, so the page is shot again until it holds still, within a bound.
    // The first unequal pair is kept, and named, for what moved.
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
    mkdirSync(RENDERS,{recursive:true})
    writeFileSync(RENDERS+'/'+name,first)
    images[name]={screen,state,variants,scale:1}
  }
}

// Adds `images` to the lightbox manifest of _build/renders, each scenario's
// beside the others'.
export function publish(images) {
  const file=RENDERS+'/lightbox.json'
  const manifest=existsSync(file)?JSON.parse(readFileSync(file,'utf8'))
    :{kind:'lightbox.manifest',version:1,images:{}}
  Object.assign(manifest.images,images)
  writeFileSync(file,JSON.stringify(manifest,null,2))
}

// Draw a fictional trail log in the test browser. No network or sample files.
async function screenshot(page, index) {
  const url = await page.evaluate(i => {
    const canvas = document.createElement('canvas')
    canvas.width = 480
    canvas.height = 820
    const c = canvas.getContext('2d')
    const [sky, hill, forest] = [
      ['#f2cf9e','#d5825a','#683b47'],
      ['#cdddea','#7191ac','#263655'],
      ['#dae2c1','#77a38d','#174941']
    ][i%3]
    function block(color,x,y,w,h) {
      c.fillStyle=color
      c.fillRect(x,y,w,h)
    }
    function type(face,text,x,y) {
      c.font=face
      c.fillStyle=forest
      c.fillText(text,x,y)
    }
    block('#fffdf7',0,0,480,820)
    type('bold 19px Georgia','Fieldbook',32,50)
    type('16px Georgia','No. 0'+(i+1),392,50)
    block(sky,22,87,436,420)
    c.beginPath()
    c.arc(320-54*(i%4),205,60,0,Math.PI*2)
    c.fillStyle='#fffae1'
    c.fill()
    for(let layer=0;layer<3;layer++) {
      for(let x=0;x<436;x++) {
        const y=300+layer*73+Math.sin(x/86+i+layer*1.5)*51+12*Math.cos(x/41+layer)
        block([hill,forest,'#fffdf7'][layer],22+x,y,1,520-y)
      }
    }
    type('17px Georgia','TRAIL  /  '+(i+1),32,565)
    type('44px Georgia',['Cedar Lake','South Ridge','Pine Valley','West Cape'][i%4],32,630)
    type('21px Georgia',(4+i)+' km     '+(315+i*82)+' m ascent',32,675)
    block(forest,32,720,416,62)
    c.fillStyle='white'
    c.fillText('Open map',192,758)
    return canvas.toDataURL()
  },index)
  return Buffer.from(url.split(',')[1],'base64')
}

// A capture of the profile, as a provider's Capture answers it: `png` drawn
// on `runtime` at scale 2, for the session's `target`, null for none.
export function captured(png,{runtime={platform:'ios',deviceFamily:'iphone',environment:'device',osVersion:'26.2'},
  target={platform:'ios',deviceFamily:'iphone'},scenario='',variant=''}={}) {
  const [pixelWidth,pixelHeight]=[png.readUInt32BE(16),png.readUInt32BE(20)]
  const observation={...(target?{target}:{}),runtime,textCategory:'large',
    bounds:{x:0,y:0,width:pixelWidth/2,height:pixelHeight/2},scale:2,limitations:[]}
  return JSON.stringify({state:{provider:'tide-xcode',session:'s1',scenario,variant,generation:1,revision:1,frame:1,observation},
    image:png.toString('base64'),digest:'sha256:'+createHash('sha256').update(png).digest('hex'),pixelWidth,pixelHeight})
}
