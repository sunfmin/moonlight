// Live scenes against the Moonlight Protocol's reference provider: two
// agents' sessions side by side, each held by its own token, a deliberate
// capture, the recording for trot-cli, and a provider restart that loses
// the scene and says so. The owner's session, behind the passkey, is driven
// in the browser by live-owner in owner.mjs.
import {spawn,execFileSync} from 'node:child_process'
import {mkdtempSync,mkdirSync,readFileSync,realpathSync,rmSync,writeFileSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join,resolve} from 'node:path'
import {once} from 'node:events'
import assert from 'node:assert/strict'
import {REFERENCE_HOSTS,MAC_ONLY_HOSTS} from 'moonlight-protocol/conformance/provider.mjs'
import {startRegistered} from 'moonlight-protocol/conformance/registry.mjs'
import {provider,provenance} from './fixture.mjs'

const iphone={platform:'ios',deviceFamily:'iphone'}
const ipad={platform:'ipados',deviceFamily:'ipad'}
const mac={platform:'macos',deviceFamily:'mac'}

// An agent's handle on one session of a Moonlight server.
export function agent(url,{id,token}) {
  const call=async (path,body)=>{
    const r=await fetch(`${url}/live/${id}/${path}`,body===undefined
      ?{headers:{'X-Moonlight-Live':token}}
      :{method:'POST',body:JSON.stringify(body),headers:{'X-Moonlight':'live','X-Moonlight-Live':token,'Content-Type':'application/json'}})
    const text=await r.text()
    return {status:r.status,json:text?JSON.parse(text):null}
  }
  const ok=async (path,body)=>{
    const {status,json}=await call(path,body)
    assert.equal(status,200,`${path}: ${JSON.stringify(json)}`)
    return json
  }
  return {id,token,call,ok}
}

export async function open(url,target) {
  const r=await fetch(`${url}/live`,{method:'POST',headers:{'X-Moonlight':'live'},body:JSON.stringify(target?{target}:{})})
  assert.equal(r.status,200,await r.clone().text())
  const session=await r.json()
  assert.equal(session.role,'agent')
  return agent(url,session)
}

async function main() {
  const exe=resolve(process.argv[2])
  const cwd=realpathSync(mkdtempSync(join(tmpdir(),'moonlight-live-')))
  const env={...process.env,HOME:cwd,XDG_DATA_HOME:cwd,MOONLIGHT_DB:join(cwd,'review.db')}
  const cli=(...args)=>JSON.parse(execFileSync(exe,args,{env,cwd,encoding:'utf8'}))
  let fixture=await provider()
  const port=new URL(fixture.url).port
  const started=Date.now()

  // A provider that is not on loopback is refused before anything listens.
  const refused=spawn(exe,['serve','--port','0','--no-discover','--provider','http://example.com:80'],{cwd,env,stdio:['ignore','pipe','pipe']})
  const [code]=await once(refused,'exit')
  assert.notEqual(code,0)

  const server=spawn(exe,['serve','--port','0','--no-discover','--provider',fixture.url],{cwd,env,stdio:['ignore','pipe','inherit']})
  try {
    const [line]=await once(server.stdout,'data',{signal:AbortSignal.timeout(20000)})
    const url=JSON.parse(line).url

    // A second server is refused that port, naming the process that has it.
    const second=spawn(exe,['serve','--port',new URL(url).port,'--no-discover'],{cwd,env,stdio:['ignore','pipe','inherit']})
    const [said]=await once(second.stdout,'data',{signal:AbortSignal.timeout(20000)})
    assert.match(JSON.parse(said).error,new RegExp(`held by process ${server.pid} `))
    assert.equal(second.exitCode??(await once(second,'exit'))[0],2)

    // Two agents, each its own session of the provider.
    const [a,b]=await Promise.all([open(url),open(url)])
    assert.notEqual(a.id,b.id)
    const [sa,sb]=await Promise.all([a.ok('state'),b.ok('state')])
    assert.notEqual(sa.state.session,sb.state.session)
    assert.equal(sa.state.scenario,'moonlight.conformance')
    const {scenarios:[scene]}=await a.ok('scenarios')
    const dark=scene.variants.find(v=>v.appearance==='dark')

    // A token reaches only its own session; nobody lists sessions but the owner.
    assert.equal((await agent(url,{id:b.id,token:a.token}).call('state')).status,404)
    assert.equal((await agent(url,{id:a.id,token:''}).call('state')).status,404)
    assert.equal((await fetch(`${url}/live`)).status,403)
    // A write without the header, or from another origin, is refused.
    assert.equal((await fetch(`${url}/live/${a.id}/act`,{method:'POST',headers:{'X-Moonlight-Live':a.token},body:'{}'})).status,403)
    assert.equal((await fetch(`${url}/live/${a.id}/act`,{method:'POST',headers:{'X-Moonlight':'live','X-Moonlight-Live':a.token,Origin:'http://evil.example'},body:'{}'})).status,403)
    // No route forwards a path the caller names.
    assert.equal((await a.call('../../status')).status,404)

    // Each agent acts in its own scene at once; neither sees the other's.
    await Promise.all([
      a.ok('act',{kind:'type',semanticId:'name',text:'Ada'}),
      b.ok('select',{scenario:scene.id,variant:dark}),
    ])
    const typed=await a.ok('act',{kind:'type',semanticId:'secret',text:'hunter2'})
    assert.deepEqual(typed.action,{kind:'type',semanticId:'secret',redacted:true})
    assert.deepEqual(typed.outcome.changed,['secret'])
    // A tap at a point acts on the control there.
    const tap=await a.ok('act',{kind:'click',x:100,y:240})
    assert.equal(tap.action.semanticId,'submit')
    assert.deepEqual(tap.outcome.changed,['status','submit'])
    const status=c=>c.controls.find(x=>x.semanticId==='status').value
    assert.equal(status(await a.ok('inspect')),'Signed in as Ada')
    assert.equal(status(await b.ok('inspect')),'')
    assert.deepEqual((await b.ok('state')).state.variant,dark)
    // An action on no control is refused with the profile's reason.
    const missing=await a.call('act',{kind:'click',semanticId:'nothing'})
    assert.equal(missing.status,409)
    assert.equal(missing.json.reason,'missing-target')

    // The wheel at a point of the list scrolls it: the row off screen comes
    // into the inspection, and the action names the list and its deltas.
    const rows=c=>c.controls.filter(x=>x.semanticId.startsWith('message:')).map(x=>x.semanticId)
    const unscrolled=await a.ok('inspect')
    assert.deepEqual(rows(unscrolled),['message:1','message:2','message:3'])
    const feed=unscrolled.controls.find(x=>x.semanticId==='feed').rect
    const scrolled=await a.ok('act',{kind:'scroll',x:feed.x+20,y:feed.y+20,dx:0,dy:112})
    assert.deepEqual(scrolled.action,{kind:'scroll',semanticId:'feed',deltaX:0,deltaY:112,redacted:false})
    assert.deepEqual(scrolled.outcome.changed,['feed'])
    assert(scrolled.state.frame>unscrolled.state.frame)
    assert.deepEqual(rows(await a.ok('inspect')),['message:3','message:4','message:5'])
    await a.ok('act',{kind:'click',semanticId:'message:5'})
    // Named by a row, the list it is in scrolls; past its end, nothing moves.
    const back=await a.ok('act',{kind:'scroll',semanticId:'message:4',dx:0,dy:-500})
    assert.deepEqual(back.action,{kind:'scroll',semanticId:'feed',deltaX:0,deltaY:-500,redacted:false})
    assert.deepEqual(rows(await a.ok('inspect')),['message:1','message:2','message:3'])
    assert.deepEqual((await a.ok('act',{kind:'scroll',semanticId:'feed',dy:-10})).outcome.changed,[])
    // Outside every list, or by a fraction of a point, a scroll is refused.
    const outside=await a.call('act',{kind:'scroll',semanticId:'submit',dx:0,dy:50})
    assert.deepEqual([outside.status,outside.json.reason],[409,'not-scrollable'])
    const fraction=await a.call('act',{kind:'scroll',semanticId:'feed',dx:0,dy:0.5})
    assert.deepEqual([fraction.status,fraction.json.code],[409,'invalid argument'])

    // The recording is the profile's ActionRecords, the secret never in it.
    const recording=await a.ok('recording')
    assert.equal(recording.kind,'moonlight.recording')
    assert.equal(recording.scenario,'moonlight.conformance')
    assert.deepEqual(recording.actions.map(r=>r.action.semanticId),['name','secret','submit','feed','message:5','feed','feed'])
    assert.deepEqual(recording.actions[3].action,scrolled.action)
    assert(!JSON.stringify(recording).includes('hunter2'))

    // A frame is shown, not kept; a capture keeps it with its state.
    const frame=await fetch(`${url}/live/${a.id}/frame`,{headers:{'X-Moonlight-Live':a.token}})
    assert.equal(frame.headers.get('content-type'),'image/png')
    assert.equal(frame.headers.get('cache-control'),'no-store')
    const shown=Number(frame.headers.get('x-moonlight-frame'))
    assert.equal(cli('feedback').versions.length,0)
    const captured=await a.ok('capture',{project:'Reference',screen:'Sign in'})
    assert.equal(captured.versions.length,1)
    const darkShot=await b.ok('capture',{project:'Reference',screen:'Sign in'})
    const versions=cli('feedback').versions
    assert.equal(versions.length,2)
    const light=versions.find(v=>v.id===captured.versions[0].id)
    assert.equal(light.scenario,'moonlight.conformance')
    assert.equal(light.variant,'en light 390×844')
    assert.equal(versions.find(v=>v.id===darkShot.versions[0].id).variant,'zh-Hans dark 390×844')
    const state=provenance({env},light.id)
    assert.equal(state.session,sa.state.session)
    assert(state.frame>=shown)

    // Reload keeps what was typed; reset starts the scenario again.
    await a.ok('reload',{})
    assert.equal(status(await a.ok('inspect')),'Signed in as Ada')
    await a.ok('reset',{})
    assert.equal(status(await a.ok('inspect')),'')

    // The provider restarts: the scene is lost, said once, and the session
    // goes on at its scenario's start in the variant it showed.
    await b.ok('act',{kind:'type',semanticId:'name',text:'Bo'})
    await fixture.close()
    fixture=await provider(port)
    const lost=await b.ok('state')
    assert.match(lost.lost,/状态.*丢失|丢失/)
    assert.deepEqual(lost.state.variant,dark)
    assert.equal((await b.ok('state')).lost,'')
    const name=c=>c.controls.find(x=>x.semanticId==='name').value
    assert.equal(name(await b.ok('inspect')),'')

    // A closed session is gone for its own token too.
    await a.ok('close',{})
    assert.equal((await a.call('state')).status,404)
    // A session started without a target captures for none: history only.
    assert.equal(cli('feedback').versions.find(v=>v.id===light.id).eligibility,'target-mismatch')
    console.log(`Live sessions on the reference provider passed in ${Date.now()-started} ms`)
  } finally {
    server.kill()
    await fixture.close()
  }
  await targets(exe,cwd,env,cli)
  await discovered(exe,cwd,env)
  rmSync(cwd,{recursive:true,force:true})
  await annotated(exe)
}

// Notes on the reference provider at profile 1.4, which names its app: they
// are filed under the project it answers, made as none has that name, and
// delivered to the checkout of the source it answers, found through the
// stand-in tracker on PATH; a provider of 1.1 names none and is refused.
async function annotated(exe) {
  const started=Date.now()
  const cwd=realpathSync(mkdtempSync(join(tmpdir(),'moonlight-annotate-')))
  const env={...process.env,HOME:cwd,XDG_DATA_HOME:cwd,MOONLIGHT_DB:join(cwd,'review.db'),
    FACTORIUM_DB:join(cwd,'tracker.json'),PATH:cwd+':'+process.env.PATH,GIT_CONFIG_NOSYSTEM:'1'}
  const run=(bin,...args)=>execFileSync(bin,args,{env,cwd,encoding:'utf8'}).trim()
  const cli=(...args)=>JSON.parse(run(exe,...args))
  writeFileSync(join(cwd,'factorium'),'#!'+process.execPath+'\n'+readFileSync('tests/standins/factorium','utf8').split('\n').slice(1).join('\n'),{mode:0o700})
  writeFileSync(join(cwd,'tracker.json'),'[]')
  // The checkout of the repository the reference provider names as its source.
  const repo=join(cwd,'moonlight-protocol')
  mkdirSync(repo)
  run('git','-C',repo,'init','-q','-b','main')
  run('git','-C',repo,'-c','user.name=Fixture','-c','user.email=test@example.invalid','commit','--allow-empty','-qm','Fixture')
  run('git','-C',repo,'remote','add','origin','https://github.com/sunfmin/moonlight-protocol.git')
  writeFileSync(join(cwd,'checkouts.json'),JSON.stringify([{name:'moonlight-protocol',path:repo,base:'main',proving:'proving'}]))
  const current=await provider()
  const legacy=await provider(0,{legacy:true})
  const server=spawn(exe,['serve','--port','0','--no-discover','--provider',current.url],{cwd,env,stdio:['ignore','pipe','inherit']})
  try {
    const [line]=await once(server.stdout,'data',{signal:AbortSignal.timeout(20000)})
    const url=JSON.parse(line).url
    assert.equal(cli('feedback').versions.length,0)
    const a=await open(url)
    const {state,annotation}=await a.ok('state')
    assert.equal(annotation,'')
    const notes=[
      {x:0.25,y:0.3,text:'Submit sits too close',token:'n1'},
      {x:0.04,y:0.11,width:0.92,height:0.26,text:'Tighten this group',token:'n2'},
    ]
    const sent=await a.ok('annotate',{frame:state.frame,notes})
    assert.equal(sent.project,'MoonlightConformance')
    assert.equal(sent.checkout,'moonlight-protocol')
    assert.equal(sent.annotations.length,2)
    const versions=cli('feedback').versions
    assert.equal(versions.length,1)
    const [v]=versions
    assert.deepEqual([v.project,v.screen,v.checkout],['MoonlightConformance','Conformance','moonlight-protocol'])
    assert.deepEqual(v.annotations.map(n=>[n.x,n.y,n.width,n.height,n.text]),notes.map(n=>[n.x,n.y,n.width??0,n.height??0,n.text]))
    // The delivery files one review on that checkout, naming the box's place
    // and the picture that draws it.
    let tickets=[]
    for(let i=0;i<100&&!(tickets.length&&tickets[0].comments.length);i++){
      tickets=JSON.parse(readFileSync(join(cwd,'tracker.json'),'utf8'))
      await new Promise(r=>setTimeout(r,100))
    }
    assert.equal(tickets.length,1,JSON.stringify(tickets))
    assert.equal(tickets[0].checkout,'moonlight-protocol')
    const said=[tickets[0].body,...tickets[0].comments.map(c=>c.text)].join('\n')
    assert.match(said,/The note marks the point 25% across and 30% down the image/)
    assert.match(said,/The note marks the box from 4% across and 11% down the image, 92% of its width wide and 26% of its height high/)
    assert.match(said,/--marked marked-2\.png/)
    // The worker's picture has both notes drawn on the version.
    const marked=join(cwd,'marked-2.png')
    const read=cli('annotation','2','--marked',marked)
    assert.deepEqual([read.number,read.width,read.height],[2,0.92,0.26])
    assert.equal(readFileSync(marked).subarray(1,4).toString(),'PNG')
    // Sent again from another session, notes go to the same project, by name.
    const b=await open(url)
    const again=await b.ok('annotate',{frame:(await b.ok('state')).state.frame,notes:[{x:0.5,y:0.5,text:'Again',token:'n3'}]})
    assert.equal(again.project,'MoonlightConformance')
    assert.deepEqual(cli('feedback').versions.map(v=>v.project),['MoonlightConformance'])
  } finally {
    server.kill()
  }
  // A provider of 1.1 names no app: its session says which profile it must
  // serve, and its notes are refused.
  const old=spawn(exe,['serve','--port','0','--no-discover','--provider',legacy.url],{cwd,env,stdio:['ignore','pipe','inherit']})
  try {
    const [line]=await once(old.stdout,'data',{signal:AbortSignal.timeout(20000)})
    const l=await open(JSON.parse(line).url)
    const {state,annotation}=await l.ok('state')
    assert.match(annotation,/协议版本是 1\.1.*1\.4/)
    const refused=await l.call('annotate',{frame:state.frame,notes:[{x:0.5,y:0.5,text:'Old',token:'n4'}]})
    assert.deepEqual([refused.status,refused.json.reason,refused.json.error],[409,'no-app',annotation])
  } finally {
    old.kill()
    await Promise.all([current.close(),legacy.close()])
  }
  rmSync(cwd,{recursive:true,force:true})
  console.log(`Notes on the reference provider at profile 1.4 passed in ${Date.now()-started} ms`)
}

// Sessions bound to a target, each on the provider whose device runtime
// serves it: a Mac with no iPhone or iPad stops those targets with what to
// connect, an iPhone's capture stands for its target where the Mac's equal
// pixels never do, and a provider of profile 1.1 serves no target.
async function targets(exe,cwd,env,cli) {
  const started=Date.now()
  const macOnly=await provider(0,{hosts:MAC_ONLY_HOSTS})
  const devices=await provider(0,{hosts:REFERENCE_HOSTS.filter(h=>h.runtime.platform!=='macos')})
  const legacy=await provider(0,{legacy:true})
  const serve=async (...fixtures)=>{
    const server=spawn(exe,['serve','--port','0','--no-discover',...fixtures.flatMap(f=>['--provider',f.url])],{cwd,env,stdio:['ignore','pipe','inherit']})
    const [line]=await once(server.stdout,'data',{signal:AbortSignal.timeout(20000)})
    return {server,url:JSON.parse(line).url}
  }
  const opening=(url,target)=>fetch(`${url}/live`,{method:'POST',headers:{'X-Moonlight':'live'},body:JSON.stringify({target})})
    .then(async r=>({status:r.status,json:await r.json()}))
  let run=await serve(macOnly,legacy)
  try {
    // Only the Mac is a device of its own family here: the iPhone and the
    // iPad stop, naming the runtimes there are and what to connect.
    const listed=await (await fetch(`${run.url}/live/targets`)).json()
    // Neither registers, so each is named by its url until a session of it
    // says which app it shows.
    assert.deepEqual(listed.apps.map(a=>a.name),[macOnly.url,legacy.url].sort())
    const by=k=>listed.apps.find(a=>a.name===macOnly.url).targets.find(t=>t.key===k)
    assert.equal(by('macos/mac').available,true)
    assert.equal(by('ios/iphone').available,false)
    assert.match(by('ios/iphone').remedy,/iPhone真机/)
    assert.match(by('ios/iphone').remedy,/兼容模式（不是真机）/)
    assert.match(by('ios/iphone').remedy,/模拟器、虚拟机、Mac 上的兼容模式/)
    assert.deepEqual(listed.runtimes.map(r=>r.serves),['macos/mac','',''])
    const refused=await opening(run.url,iphone)
    assert.deepEqual([refused.status,refused.json.reason],[409,'target-unavailable'])
    assert.equal((await opening(run.url,ipad)).json.reason,'target-unavailable')
    // The Mac's session is bound to the Mac for its life.
    const m=await open(run.url,mac)
    const state=await m.ok('state')
    assert.deepEqual(state.target,mac)
    assert.equal(state.app.name,'MoonlightConformance')
    assert.equal(state.runtime.environment,'device')
    const {scenarios:[scene]}=await m.ok('scenarios')
    const switched=await m.call('select',{scenario:scene.id,target:iphone})
    assert.deepEqual([switched.status,switched.json.reason],[409,'target-switch'])
    assert.match(switched.json.error,/新会话/)
    await m.ok('select',{scenario:scene.id,target:mac})
    const shot=await m.ok('capture',{project:'Targets',screen:'Sign in'})
    assert.equal(shot.versions.length,1)
  } finally {
    run.server.kill()
  }
  run=await serve(devices,macOnly)
  try {
    // With an iPhone connected, the iPhone's session opens on it; the Mac's
    // on the Mac-only host, each its own provider.
    const p=await open(run.url,iphone)
    const q=await open(run.url,ipad)
    const m=await open(run.url,mac)
    assert.equal((await p.ok('state')).runtime.deviceFamily,'iphone')
    assert.equal((await q.ok('state')).runtime.deviceFamily,'ipad')
    assert.equal((await m.ok('state')).runtime.deviceFamily,'mac')
    await p.ok('capture',{project:'Targets',screen:'Sign in'})
    await q.ok('capture',{project:'Targets',screen:'Sign in'})
    const versions=cli('feedback').versions.filter(v=>v.project==='Targets')
    const of=k=>versions.filter(v=>v.target===k)
    assert.deepEqual(of('ios/iphone').map(v=>v.eligibility),[''])
    assert.deepEqual(of('ipados/ipad').map(v=>v.eligibility),[''])
    assert.deepEqual(of('macos/mac').map(v=>v.eligibility),[''])
    assert.equal(of('ios/iphone')[0].observation.runtime.environment,'device')
    // An agent asks the owner about the iPhone's version; the Mac's equal
    // look never stands for it.
    const asked=JSON.parse(execFileSync(exe,['request','--version',String(of('ios/iphone')[0].id),'--note','iPhone sign in'],{env,cwd,encoding:'utf8'}))
    assert.equal(asked.changed,true)
  } finally {
    run.server.kill()
  }
  run=await serve(legacy)
  try {
    // A provider of profile 1.1 serves no target; a session without one is
    // kept, its captures of unknown provenance.
    assert.equal((await opening(run.url,iphone)).json.reason,'target-unavailable')
    const l=await open(run.url)
    assert.equal((await l.ok('state')).runtime,null)
    await l.ok('capture',{project:'Legacy',screen:'Sign in'})
    const kept=cli('feedback').versions.find(v=>v.project==='Legacy')
    assert.deepEqual([kept.target,kept.eligibility],['','unknown-provenance'])
  } finally {
    run.server.kill()
    await Promise.all([macOnly.close(),devices.close(),legacy.close()])
  }
  console.log(`Target-bound live sessions passed in ${Date.now()-started} ms`)
}

// The reference provider found by the file it registers: a serve given no
// provider lists it once it starts and drops it, and its sessions, once it
// stops, with no restart; `--no-discover` sees none of it.
async function discovered(exe,cwd,env) {
  const started=Date.now()
  const state=join(cwd,'state')
  const serve=async (...flags)=>{
    const server=spawn(exe,['serve','--port','0',...flags],{cwd,env:{...env,XDG_STATE_HOME:state},stdio:['ignore','pipe','inherit']})
    const [line]=await once(server.stdout,'data',{signal:AbortSignal.timeout(20000)})
    return {server,url:JSON.parse(line).url}
  }
  const listed=async url=>(await fetch(`${url}/live/targets`)).json()
  const onIphone=now=>now.apps[0]?.targets.find(t=>t.key==='ios/iphone')
  // Waits until what `url` lists is `settled`, and answers it. A provider is
  // listed as connected before its runtimes are known.
  const until=async (url,what,settled)=>{
    let now
    for(const end=Date.now()+15000;Date.now()<end;){
      now=await listed(url)
      if(settled(now))return now
      await new Promise(r=>setTimeout(r,100))
    }
    assert.fail(`never ${what}: ${JSON.stringify(now)}`)
  }
  const command=`"${process.execPath}" "${resolve('node_modules/moonlight-protocol/conformance/run.mjs')}" --serve 0`
  const [run,deaf]=[await serve(),await serve('--no-discover')]
  let fixture
  try {
    assert.equal((await listed(run.url)).connected,false)
    const none=await fetch(`${run.url}/live`,{method:'POST',headers:{'X-Moonlight':'live'},body:'{}'})
    assert.deepEqual([none.status,(await none.json()).reason],[409,'no-provider'])
    fixture=await startRegistered(command,state)
    const now=await until(run.url,'an iPhone to open on',now=>onIphone(now)?.available)
    assert.deepEqual(now.apps.map(a=>a.name),['MoonlightConformance'])
    assert.equal(onIphone(now).provider,fixture.url)
    const session=await open(run.url,iphone)
    assert.equal((await session.ok('state')).runtime.deviceFamily,'iphone')
    assert.equal((await listed(deaf.url)).connected,false)
    await fixture.stop()
    assert.deepEqual((await until(run.url,'without a provider',now=>!now.connected)).runtimes,[])
    assert.equal((await session.call('state')).status,404)
    // One that runs before the serve is there from its first answer.
    fixture=await startRegistered(command,state)
    const second=await serve()
    try {assert.equal((await listed(second.url)).connected,true)} finally {second.server.kill()}
  } finally {
    run.server.kill()
    deaf.server.kill()
    fixture?.end()
  }
  console.log(`Providers found in the registry passed in ${Date.now()-started} ms`)
}

if (import.meta.url===`file://${process.argv[1]}`) await main()
