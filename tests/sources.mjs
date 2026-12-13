import {spawn,execFileSync,execFile} from 'node:child_process'
import {mkdtempSync,realpathSync,rmSync,writeFileSync,mkdirSync,readFileSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join,resolve} from 'node:path'
import {promisify} from 'node:util'
import assert from 'node:assert/strict'

import {DatabaseSync} from 'node:sqlite'
import {once} from 'node:events'
import {setTimeout as wait} from 'node:timers/promises'

const exe=resolve(process.argv[2])
const real=process.argv[3]==='real'
if(real)assert(!process.env.FACTORIUM_WORKER)
const cwd=realpathSync(mkdtempSync(join(tmpdir(),'moonlight-source-')))
const env={...process.env,HOME:cwd,XDG_DATA_HOME:cwd,MOONLIGHT_DB:join(cwd,'review.db'),
  FACTORIUM_DB:join(cwd,real?'scratch.db':'tracker.json'),PATH:cwd+':'+process.env.PATH,
  GIT_CONFIG_NOSYSTEM:'1',GIT_ALLOW_PROTOCOL:'file'}
const options={env,cwd,encoding:'utf8',timeout:20000}
const run=(bin,...args)=>execFileSync(bin,args,options).trim()
const cli=(...args)=>JSON.parse(run(exe,...args))
const tracker=(...args)=>JSON.parse(run('factorium',...args))
const list=()=>tracker('checkout','list')
function repo(name,base='main',origin='.') {
  const dir=join(cwd,name)
  const git=(...args)=>run('git','-C',dir,...args)
  mkdirSync(dir)
  git('init','-q','-b',base)
  git('-c','user.name=Fixture','-c','user.email=test@example.invalid','commit','--allow-empty','-qm','Fixture')
  git('remote','add','origin',origin)
  return dir
}
const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgiPgPAAGzAVj4UtvuAAAAAElFTkSuQmCC','base64')
let server,url
async function start(){
  server=spawn(exe,['serve','--port','0'],{cwd,env,stdio:['ignore','pipe','inherit']})
  const [line]=await once(server.stdout,'data',{signal:AbortSignal.timeout(20000)})
  url=JSON.parse(line).url
}
async function stop(){
  if(server && server.exitCode===null && !server.signalCode) {
    const ended=once(server,'exit')
    server.kill('SIGTERM')
    await ended
  }
}
async function post(edit,status=200){
  const r=await fetch(url+'/review',{method:'POST',headers:{'X-Moonlight':'review','content-type':'application/json'},body:JSON.stringify(edit)})
  assert.equal(r.status,status)
  if(r.ok)return r.json()
}
const pin=(text,id=1)=>post(['Pin',id,.2,.4,text,text])
const read=async()=> (await (await fetch(url+'/library')).json()).versions
async function delivered(id){
  for(let i=0;i<100;i++){
    const note=(await read()).flatMap(v=>v.annotations).find(n=>n.id===id)
    if(note?.issue || note?.failure)return note
    await wait(100)
  }
  assert.fail('no receipt for '+id)
}
const set=(name,contents='')=>writeFileSync(join(cwd,name),contents)
const remove=name=>rmSync(join(cwd,name))
const tickets=()=>tracker('issue','list','atlas','--closed')
async function flow(args) {
  await start()
  assert.equal((await read())[0].checkout,'atlas')
  if(!real) {
    remove('checkouts.json')
    set('interrupt-add')
    await post(['Pin',1,2,.4,'invalid','token'],400)
    assert.equal(list().length,0)
  }
  const [a,b]=await Promise.all([pin('first'),pin('first'),promisify(execFile)(exe,args,options)])
  assert.deepEqual([a.changed,b.changed].sort(),[false,true])
  assert.equal((await delivered(1)).action,'created')
  assert.equal(list().length,1)
  assert.equal(tickets().length,1)
  await pin('second')
  assert.equal((await delivered(2)).action,'appended')
  const report=tracker('issue','show','atlas','1')
  assert.equal(report.comments.length,1)
  assert.match(report.comments[0].text,/moonlight handle 2 OUTCOME/)
  cli('handle','2','Moved', '--store',report.body.match(/--store (\w+)/)[1])
  await stop()
  await start()
  assert.equal((await pin('first')).changed,false)
  const versions=await read()
  assert.equal(versions.length,1)
  assert.deepEqual(versions[0].annotations.map(n=>[n.issue,n.response]),[[1,''],[1,'Moved']])
  assert.equal(tickets().length,1)
  assert.equal(tracker('issue','show','atlas','1').comments.length,1)
  await stop()
  console.log(real?'Real Factorium':'Stand-in','1 checkout, 1 version, 1 ticket, 1 follow-up, reply to #2 and restart passed')
}
async function migration(dir) {
  env.MOONLIGHT_DB=join(cwd,'older.db')
  const out=['--shot','Map=outside.png']
  for(const project of ['atlas','Unknown','garden'])cli('ingest',project,...out)
  cli('bind','garden','garden')
  cli('unbind','garden')
  const db=new DatabaseSync(env.MOONLIGHT_DB)
  // Back to the schema of version 3: undo migrations 6, 5 and 4.
  db.exec(`ALTER TABLE versions DROP COLUMN target; ALTER TABLE versions DROP COLUMN eligibility;
    DROP TABLE requests; DROP TABLE verdicts; DROP TABLE owners;
    ALTER TABLE versions DROP COLUMN scenario; ALTER TABLE versions DROP COLUMN variant;
    ALTER TABLE versions DROP COLUMN source; ALTER TABLE versions DROP COLUMN provenance;
    DROP TABLE sources; ALTER TABLE deliveries DROP COLUMN origin;
    PRAGMA user_version=3;
    INSERT INTO annotations(version,x,y,body,token) VALUES(1,.1,.4,'old','old');`)
  db.close()
  await start()
  const [off,unknown,known]=await read()
  assert.equal(known.checkout,'atlas')
  assert.equal(known.annotations[0].attempt,0)
  assert.equal(off.checkout,'')
  assert.match(off.reason,/关闭/)
  assert.match(unknown.reason,/--repo/)
  const info=cli('ingest','Unknown',...out,'--repo',dir)
  assert.equal(info.checkout,'atlas')
  assert.equal(info.versions[0].id,2)
  assert.equal((await read()).length,3)
  assert.equal(tickets().length,1)
  await post(['Send',1,0])
  assert.equal((await delivered(1)).action,'created')
  assert.equal(tickets().length,2)
  await stop()
  console.log('Legacy exact origin, opt-out history, unchanged source repair and explicit old note send passed')
}
async function edgeCases(dir,args) {
  assert.equal(readFileSync(join(cwd,'adds'),'utf8'),'atlas\natlas\n')
  remove('interrupt-add')
  cli('unbind','Field Notes')
  assert.equal(cli(...args).checkout,'')
  await start()
  await pin('local')
  assert.equal((await read())[0].annotations[2].attempt,0)
  await stop()
  cli('bind','Field Notes','override')
  assert.equal(cli(...args).checkout,'override')
  assert.equal(cli('feedback').versions[0].annotations[0].checkout,'atlas')
  const out=['--shot','Map=outside.png']
  set('outside.png',png)
  assert.equal(cli('ingest','atlas',...out).checkout,'')
  const outside=['ingest','atlas',...out,'--repo',dir]
  assert.equal(cli(...outside).checkout,'atlas')
  assert.equal(cli(...outside).versions[0].revision,1)
  const other=repo('mirror','main','https://user:secret@EXAMPLE.invalid/team/coast.git')
  const work=repo('work','main','git@example.invalid:team/coast.git')
  tracker('checkout','add','known',other)
  const use=(project,path)=>cli('ingest',project,...out,'--repo',path)
  assert.equal(use('海岸',work).checkout,'known')
  assert.throws(()=>use('invalid',join(cwd,'missing')))
  assert.equal(use('removed tree',repo('coast2','main','ssh://git@EXAMPLE.invalid:22/team/coast.git')).checkout,'known')
  assert.doesNotMatch(JSON.stringify(cli('feedback')),/secret|example.invalid|moonlight-source-/)
  const conflict=repo('another','main','ssh://git@example.invalid/other/atlas.git')
  assert.match(use('wrong',conflict).reason,/同名/)
  writeFileSync(join(work,'shot.png'),png)
  assert.match(cli('ingest','mixed','--shot','A='+work+'/shot.png','--shot','B='+dir+'/lake.png').reason,/不一致/)
  assert.equal(list().length,2)
  const fresh=repo('garden')
  run('git','-C',fresh,'branch','master')
  assert.match(use('retry',fresh).reason,/origin\/HEAD/)
  run('git','-C',fresh,'update-ref','refs/remotes/origin/main','HEAD')
  run('git','-C',fresh,'symbolic-ref','refs/remotes/origin/HEAD','refs/remotes/origin/main')
  const adds=()=>readFileSync(join(cwd,'adds'),'utf8')
  const before=adds()
  const path=env.PATH
  env.PATH=join(cwd,'tools')
  mkdirSync(env.PATH)
  writeFileSync(join(env.PATH,'git'),'#!/bin/sh\nexec /usr/bin/git "$@"\n',{mode:0o700})
  assert.match(use('retry',fresh).reason,/Factorium 命令不可用/)
  env.PATH=path
  set('list-failure')
  assert.match(use('retry',fresh).reason,/checkout list/)
  assert.equal(adds(),before)
  remove('list-failure')
  set('refuse-add')
  assert.match(use('retry',fresh).reason,/注册失败/)
  remove('refuse-add')
  rmSync(join(cwd,'coast2'),{recursive:true})
  await start()
  const v=(await read()).find(v=>v.project==='retry')
  assert.equal(v.checkout,'garden')
  assert.equal((await read()).find(v=>v.project==='removed tree').checkout,'known')
  assert.equal((await read()).find(v=>v.id===1).annotations[2].attempt,0)
  // An interrupted first issue request must never let a retry follow a reused checkout name.
  set('fail-issues')
  await pin('retry once',v.id)
  const failed=await delivered(4)
  assert.equal(failed.status,'failed')
  remove('fail-issues')
  const saved=list()
  set('checkouts.json',JSON.stringify(saved.map(c=>c.name==='garden'?{...c,path:work}:c)))
  await post(['Send',4,1])
  assert.match((await delivered(4)).failure,/原投递目标/)
  assert.equal(tracker('issue','list','garden').length,0)
  set('checkouts.json',JSON.stringify(saved.filter(c=>c.name!=='garden')))
  await Promise.all([post(['Send',4,2]),post(['Send',4,2])])
  const retried=await delivered(4)
  assert.deepEqual([retried.checkout,retried.issue,retried.attempt],['garden',1,3])
  assert.equal(tracker('issue','list','garden').length,1)
  await stop()
  console.log('Explicit override, opt-out, outside renders, SSH/HTTPS, conflict, list failure, failed registration and startup repair passed')
}

try {
  if(!real) {
    writeFileSync(env.FACTORIUM_DB,'[]')
    writeFileSync(join(cwd,'factorium'),'#!'+process.execPath+'\n'+readFileSync('tests/standins/factorium','utf8').split('\n').slice(1).join('\n'),{mode:0o700})
  }
  for(const tool of ['ssh','rex','factorium-rex']) {
    writeFileSync(join(cwd,tool),'#!/bin/sh\ntouch "'+cwd+'/unexpected"\nexit 1\n',{mode:0o700})
  }
  const dir=repo('atlas','master')
  const linked=join(cwd,'review tree')
  // Disposable Git administrative files, no change to the developer's worktrees.
  const admin=join(dir,'.git/worktrees/review')
  mkdirSync(admin,{recursive:true})
  mkdirSync(linked)
  writeFileSync(join(linked,'.git'),'gitdir: '+admin+'\n')
  writeFileSync(join(admin,'gitdir'),join(linked,'.git')+'\n')
  writeFileSync(join(admin,'commondir'),'../..\n')
  writeFileSync(join(admin,'HEAD'),run('git','-C',dir,'rev-parse','HEAD')+'\n')
  writeFileSync(join(linked,'lake.png'),png)
  const role=join(cwd,'.local/share/roles/web-cli')
  mkdirSync(role,{recursive:true})
  writeFileSync(join(role,'rolesmith.toml'),'')
  writeFileSync(join(dir,'lake.png'),png)
  const args=['ingest','Field Notes','--shot','Lake='+linked+'/lake.png']
  cli(...args,'--dry-run')
  assert.throws(()=>cli(...args,'--shot','Missing=missing.png'))
  assert.deepEqual(list(),[])
  const results=await Promise.all([1,2].map(()=>promisify(execFile)(exe,args,options)))
  for(const {stdout} of results)assert.equal(JSON.parse(stdout).checkout,'atlas')
  assert.equal(cli('feedback').versions.length,1)
  assert.deepEqual(list().map(c=>[c.name,c.path,c.base,c.proving]),[['atlas',dir,'master','proving']])
  console.log('Concurrent ingest, dry run, invalid batch and master registration passed')
  assert.equal(list()[0].role,role)
  await flow(args)
  if(!real) {
    await edgeCases(dir,args)
    assert.doesNotMatch(JSON.stringify(cli('db','export')),/secret|example.invalid|moonlight-source-/)
    await migration(dir)
    assert.equal(run('git','-C',linked,'rev-parse','--show-toplevel'),linked)
    assert.doesNotMatch(JSON.stringify(cli('db','export')),/secret|example.invalid|moonlight-source-/)
  }
} finally {
  await stop()
  assert.throws(()=>readFileSync(join(cwd,'unexpected')), {code:'ENOENT'})
  rmSync(cwd,{recursive:true,force:true})
}
