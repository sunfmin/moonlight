// An upgrade under an open live session, as the service meets it: what keeps
// the server running here stands in for launchd, starting the installed
// program again whenever it ends, on a port and a store of the test's own.
// The running version becomes the installed one with no command typed, and
// the page goes back to its app, its scene and its unsent notes after one sign-in.
import {execFileSync,spawn} from 'node:child_process'
import {once} from 'node:events'
import {createServer} from 'node:net'
import {copyFileSync,mkdirSync,readFileSync,renameSync,symlinkSync,writeFileSync} from 'node:fs'
import {join} from 'node:path'
import assert from 'node:assert/strict'
import {REFERENCE_HOSTS} from 'moonlight-protocol/conformance/provider.mjs'
import {main,passkey,publish,registeredApp,shooter} from './fixture.mjs'

await main(import.meta,swap)

// A copy of the program at `from` that says it is another version, of the
// same length: what an upgrade installs, for real, with no second build.
function upgrade(from,to) {
  const version=execFileSync(from,['--version'],{encoding:'utf8'}).trim().split(' ')[1]
  const next=version.slice(0,-1)+(version.endsWith('9')?'8':'9')
  const bytes=readFileSync(from)
  for(const coding of ['utf16le','latin1']) {
    const [was,now]=[Buffer.from(version,coding),Buffer.from(next,coding)]
    for(let at=bytes.indexOf(was);at>=0;at=bytes.indexOf(was,at))now.copy(bytes,at)
  }
  writeFileSync(to,bytes,{mode:0o755})
  execFileSync('/usr/bin/codesign',['-f','-s','-',to],{stdio:'ignore'})
  assert.equal(execFileSync(to,['--version'],{encoding:'utf8'}).trim(),`moonlight ${next}`)
}

// Points `link` at `target` in one step, as Homebrew's opt is moved.
function install(link,target) {
  symlinkSync(target,link+'.new')
  renameSync(link+'.new',link)
}

async function freePort() {
  const held=createServer().listen(0,'127.0.0.1')
  await once(held,'listening')
  const {port}=held.address()
  held.close()
  await once(held,'close')
  return port
}

async function swap(t) {
  const [first,second]=['1','2'].map(v=>{
    mkdirSync(join(t.cwd,v))
    return join(t.cwd,v,'moonlight')
  })
  copyFileSync(t.exe,first)
  upgrade(first,second)
  const installed=join(t.cwd,'installed')
  install(installed,first)
  // Two apps that serve the same targets, so only the one named is the same.
  const apps=[]
  for(const name of ['BeanLog','TeaShelf'])apps.push(await registeredApp(name,REFERENCE_HOSTS,t.env.XDG_STATE_HOME))
  const port=await freePort()
  t.url='http://localhost:'+port
  const started=[]
  let kept=true,server
  const keep=()=>{
    server=spawn(installed,['serve','--port',String(port),'--until-upgraded'],
      {cwd:t.cwd,env:t.env,stdio:['ignore','pipe','pipe']})
    const run={pid:server.pid,at:Date.now(),said:''}
    server.stderr.on('data',d=>{run.said+=d})
    started.push(run)
    server.on('exit',code=>{
      Object.assign(run,{code,ended:Date.now()})
      if(kept)keep()
    })
  }
  keep()
  const answers=async()=>{
    for(const end=Date.now()+20000;Date.now()<end;await new Promise(r=>setTimeout(r,50)))
      if(await fetch(t.url+'/owner').then(r=>r.ok,()=>false))return
    assert.fail('the server does not answer')
  }
  // One started by hand, without the flag, on a store of its own.
  const plain=spawn(installed,['serve','--port','0','--no-discover'],
    {cwd:t.cwd,env:{...t.env,MOONLIGHT_DB:join(t.cwd,'plain.db')},stdio:['ignore','pipe','inherit']})
  try {
    const [line]=await once(plain.stdout,'data',{signal:AbortSignal.timeout(20000)})
    await answers()
    const page=await t.browser.newPage({viewport:{width:1280,height:844},locale:'zh-CN',reducedMotion:'reduce',deviceScaleFactor:1})
    page.setDefaultTimeout(10000)
    const cdp=await passkey(page)
    let touches=0
    cdp.on('WebAuthn.credentialAsserted',()=>{touches++})
    await page.goto(t.url+'/#page=live')
    await page.evaluate(()=>{window.stayed=true})
    await page.locator('.app-row').filter({hasText:'TeaShelf'}).click()
    await page.click('.live .start:not([disabled])')
    await page.waitForSelector('.screen img')
    // Another variant than the one the provider starts at, and two notes: one
    // with words, one being written as the server goes.
    await page.click('.segments.appearance button:text-is("深色")')
    const chosen='zh-Hans dark 390×844'
    await page.waitForFunction(label=>document.querySelector('.identity')?.textContent.includes(label),chosen)
    await page.waitForSelector('.screen:not(.busy)')
    const scene=['TeaShelf',await page.innerText('.identity .title'),chosen]
    const host=await page.innerText('.live .host small')
    const at=await page.locator('.screen').boundingBox()
    await page.mouse.click(at.x+100,at.y+60)
    await page.fill('.marked-notes li >> nth=0 >> textarea','Lift the title')
    await page.mouse.click(at.x+200,at.y+120)
    await page.fill('.marked-notes li >> nth=1 >> textarea','Half a wo')
    await page.waitForSelector('.annotate .deliver:not([disabled])')
    touches=0

    const since=Date.now()
    install(installed,second)
    await page.waitForSelector('.resume-session .start:not([disabled])',{timeout:30000})
    const ready=Date.now()
    await page.keyboard.type('rd')
    assert.equal(started.length,2,JSON.stringify(started))
    assert.equal(started[0].code,0)
    assert.match(started[0].said,/ends, as moonlight \S+ is installed/)
    const running=execFileSync('/usr/sbin/lsof',['-p',String(server.pid),'-a','-d','txt','-Fn'],{encoding:'utf8'})
    assert.match(running,/\/2\/moonlight/,'the installed version runs')
    const words=()=>page.locator('.marked-notes li textarea').evaluateAll(is=>is.map(i=>i.value))
    assert.deepEqual(await words(),['Lift the title','Half a word'])
    const images={}
    const picture=(width,input)=>shooter(page,{images,touch:input,width,appearance:'light'})
    await picture(1280,false)('live','ended')
    await page.setViewportSize({width:390,height:844})
    await picture(390,true)('live','ended')
    await page.setViewportSize({width:1280,height:844})

    const signing=Date.now()
    await page.click('.resume-session .start')
    await page.waitForSelector('.resume-session',{state:'detached'})
    await page.waitForFunction(scene=>scene.every(s=>document.querySelector('.identity')?.textContent.includes(s)),scene)
    // The scene is named from the frame still held; the host's scale and text
    // size come with the new session's first state.
    await page.waitForFunction(host=>document.querySelector('.live .host small')?.innerText===host,host).catch(()=>{})
    const back=Date.now()
    assert.equal(touches,1,'one touch of the passkey')
    assert.equal(await page.innerText('.live .host small'),host)
    assert.deepEqual(await words(),['Lift the title','Half a word'])
    assert.equal(await page.evaluate(()=>window.stayed),true,'the page was not reloaded')
    // The notes are sent from there, on the very frame they were made on,
    // which the server before this one held.
    await page.click('.marked-notes .number >> nth=0')
    assert.equal(await page.locator('.screen.active .pin').count(),2)
    await page.click('.annotate .deliver')
    await page.waitForSelector('.annotate .sent').catch(async e=>{throw new Error(e.message+await page.innerText('.live'))})
    const [version]=t.cli('feedback').versions
    assert.deepEqual([version.variant,version.annotations.map(a=>a.text)],[chosen,['Lift the title','Half a word']])
    const {url}=JSON.parse(line)
    assert.ok(await fetch(url+'/owner').then(r=>r.ok,()=>false),'a server without --until-upgraded ended at the upgrade')
    publish(images)
    const s=ms=>(ms/1000).toFixed(1)+' s'
    console.log(`Swapped with a session open passed: old version ended ${s(started[0].ended-since)} after the install, `+
      `the page asked for the passkey at ${s(ready-since)}, and showed the same scene ${s(back-signing)} after it was pressed`)

    // Killed, it answers again with no person.
    const before=started.length
    server.kill('SIGKILL')
    for(const end=Date.now()+10000;started.length===before&&Date.now()<end;)await new Promise(r=>setTimeout(r,20))
    await answers()
    await page.close()
  } finally {
    kept=false
    for(const each of [server,plain])if(each.exitCode===null&&!each.signalCode){
      const ended=once(each,'exit')
      each.kill('SIGTERM')
      await ended
    }
    for(const app of apps)await app.close()
  }
}
