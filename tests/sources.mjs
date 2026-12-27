import {spawn,execFileSync,execFile} from 'node:child_process'
import {mkdtempSync,realpathSync,rmSync,writeFileSync,mkdirSync,readFileSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join,resolve} from 'node:path'
import {promisify} from 'node:util'
import assert from 'node:assert/strict'
import {schema3,source} from './fixture.mjs'
import {once} from 'node:events'

const exe=resolve(process.argv[2])
const cwd=realpathSync(mkdtempSync(join(tmpdir(),'moonlight-source-')))
const env={...process.env,HOME:cwd,XDG_DATA_HOME:cwd,MOONLIGHT_DB:join(cwd,'review.db'),
  PATH:cwd+':'+process.env.PATH,
  GIT_CONFIG_NOSYSTEM:'1',GIT_ALLOW_PROTOCOL:'file'}
const options={env,cwd,encoding:'utf8',timeout:20000}
const run=(bin,...args)=>execFileSync(bin,args,options).trim()
const cli=(...args)=>JSON.parse(run(exe,...args))
const saved=project=>source({env},project)
const plan=project=>run(exe,'feedback','--project',project,'--plan')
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
  server=spawn(exe,['serve','--port','0','--no-discover'],{cwd,env,stdio:['ignore','pipe','inherit']})
  const [line]=await once(server.stdout,'data',{signal:AbortSignal.timeout(20000)})
  // A server that cannot start prints why in place of its url: fail with it.
  url=(()=>{try{return JSON.parse(line).url}catch{}})()
  assert.ok(url,`serve printed no url: ${line}`)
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
// Every version, as the studio reads them: each project's, when it opens it.
const read=async()=>{
  const json=async path=>(await fetch(url+path)).json()
  const {projects}=await json('/library')
  const versions=[]
  for(const {project} of projects)versions.push(...(await json('/library?project='+encodeURIComponent(project))).versions)
  return versions.sort((a,b)=>b.submission-a.submission||a.id-b.id)
}
async function flow(args) {
  await start()
  await post(['Pin',1,2,.4,'invalid','token'],400)
  assert.equal(plan('Field Notes'),'')
  const [a,b]=await Promise.all([pin('first'),pin('first'),promisify(execFile)(exe,args,options)])
  assert.deepEqual([a.changed,b.changed].sort(),[false,true])
  await pin('second')
  const work=plan('Field Notes')
  assert.match(work,/^=== moonlight-1\nkind: review\n\n/)
  assert.equal(work.match(/^=== /gm).length,1)
  assert.deepEqual(work.match(/^moonlight handle \d+ OUTCOME/gm),['moonlight handle 1 OUTCOME','moonlight handle 2 OUTCOME'])
  cli('handle','2','Moved','--store',work.match(/--store '(\w+)'/)[1])
  await stop()
  await start()
  assert.equal((await pin('first')).changed,false)
  const versions=await read()
  assert.equal(versions.length,1)
  assert.deepEqual(versions[0].annotations.map(n=>[n.status,n.response]),[['local',''],['handled','Moved']])
  assert.match(plan('Field Notes'),/moonlight handle 1 OUTCOME/)
  assert.doesNotMatch(plan('Field Notes'),/moonlight handle 2/)
  await stop()
  console.log('Concurrent pins, idempotent import, scoped feedback, reply and restart passed')
}
async function migration(dir) {
  env.MOONLIGHT_DB=join(cwd,'older.db')
  const out=['--shot','Map=outside.png']
  for(const project of ['atlas','Unknown','garden'])cli('ingest',project,...out)
  schema3({env})
  await start()
  const versions=await read()
  assert.equal(versions.length,3)
  assert.equal(versions.find(v=>v.project==='atlas').annotations[0].text,'old')
  assert.match(plan('atlas'),/moonlight handle 1 OUTCOME/)
  const info=cli('ingest','Unknown',...out,'--repo',dir)
  assert.equal(saved('Unknown').root,dir)
  assert.equal(info.versions[0].id,2)
  assert.equal((await read()).length,3)
  cli('handle','1','Done')
  assert.equal(plan('atlas'),'')
  assert.equal(cli('feedback','--project','atlas').versions[0].annotations[0].response,'Done')
  await stop()
  console.log('Legacy note, unchanged source repair and local reply passed')
}
async function edgeCases(dir) {
  const out=['--shot','Map=outside.png']
  writeFileSync(join(cwd,'outside.png'),png)
  const initial=cli('ingest','atlas',...out)
  assert.equal(saved('atlas').root,'')
  const outside=['ingest','atlas',...out,'--repo',dir]
  assert.equal(cli(...outside).versions[0].id,initial.versions[0].id)
  assert.equal(saved('atlas').root,dir)
  assert.equal(cli(...outside).versions[0].revision,1)
  const other=repo('mirror','main','https://user:secret@EXAMPLE.invalid/team/coast.git')
  const work=repo('work','main','git@example.invalid:team/coast.git')
  const use=(project,path)=>cli('ingest',project,...out,'--repo',path)
  use('海岸',work)
  assert.equal(saved('海岸').origin,'example.invalid/team/coast')
  assert.throws(()=>use('invalid',join(cwd,'missing')))
  use('mirror',other)
  const tree=repo('coast2','main','ssh://git@EXAMPLE.invalid:22/team/coast.git')
  use('removed tree',tree)
  assert.equal(saved('mirror').origin,saved('海岸').origin)
  assert.equal(saved('removed tree').origin,saved('海岸').origin)
  assert.doesNotMatch(JSON.stringify(cli('feedback')),/secret|example.invalid|moonlight-source-/)
  writeFileSync(join(work,'shot.png'),png)
  cli('ingest','mixed','--shot','A='+work+'/shot.png','--shot','B='+dir+'/lake.png')
  assert.equal(saved('mixed').mode,'ambiguous')
  assert.equal(saved('mixed').root,'')
  use('mixed',dir)
  assert.equal(saved('mixed').root,dir)
  assert.equal(saved('mixed').mode,'auto')
  rmSync(tree,{recursive:true})
  await start()
  const v=(await read()).find(v=>v.project==='removed tree')
  await pin('separate',v.id)
  assert.match(plan('removed tree'),/moonlight handle 3 OUTCOME/)
  assert.doesNotMatch(plan('Field Notes'),/moonlight handle 3/)
  await stop()
  console.log('Explicit Git source, SSH/HTTPS, ambiguous sources and a missing tree passed')
}

try {
  for(const tool of ['ssh','rex','ringmaster']) {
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
  writeFileSync(join(dir,'lake.png'),png)
  const args=['ingest','Field Notes','--shot','Lake='+linked+'/lake.png']
  cli(...args,'--dry-run')
  assert.throws(()=>cli(...args,'--shot','Missing=missing.png'))
  assert.equal(saved('Field Notes'),undefined)
  const results=await Promise.all([1,2].map(()=>promisify(execFile)(exe,args,options)))
  for(const {stdout} of results)assert.equal(JSON.parse(stdout).versions[0].id,1)
  assert.equal(cli('feedback').versions.length,1)
  assert.equal(saved('Field Notes').root,dir)
  console.log('Concurrent ingest, dry run, invalid batch and linked tree passed')
  await flow(args)
  await edgeCases(dir)
  assert.doesNotMatch(JSON.stringify(cli('db','export')),/secret|example.invalid|moonlight-source-/)
  await migration(dir)
  assert.equal(run('git','-C',linked,'rev-parse','--show-toplevel'),linked)
  assert.doesNotMatch(JSON.stringify(cli('db','export')),/secret|example.invalid|moonlight-source-/)
} finally {
  await stop()
  assert.throws(()=>readFileSync(join(cwd,'unexpected')), {code:'ENOENT'})
  rmSync(cwd,{recursive:true,force:true})
}
