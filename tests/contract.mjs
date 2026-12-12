#!/usr/bin/env node
// Compare only fields Moonlight consumes. Both sides use disposable state.
import {spawnSync,execFileSync} from 'node:child_process'
import {mkdtempSync,realpathSync,rmSync,writeFileSync} from 'node:fs'
import {join} from 'node:path'
import {tmpdir} from 'node:os'
import assert from 'node:assert/strict'

const [exe,scenario]=process.argv.slice(2)
const real=exe==='factorium'
const cwd=mkdtempSync(join(tmpdir(),'moonlight-contract-'))
const env={...process.env,HOME:cwd,XDG_DATA_HOME:cwd,FACTORIUM_DB:join(cwd,real?'scratch.db':'tracker.json')}
function call(...args) {
  const r=spawnSync(exe,args,{cwd,env,encoding:'utf8',timeout:15000})
  assert([0,1].includes(r.status),r.stderr)
  const value=JSON.parse(r.stdout)
  if(r.status===1)return value.error.code
  return value
}
function shape(t) {
  return [t.checkout,t.number,t.title,t.status,t.worker]
}
try {
  writeFileSync(join(cwd,'tracker.json'),'[]')
  if(scenario==='empty') {
    console.log(call('issue','list','atlas','--closed'))
    console.log(call('issue','show','atlas','1'))
  } else {
    if(real) {
      assert(!process.env.FACTORIUM_WORKER)
      const git=(...args)=>execFileSync('git',args,{cwd,env})
      git('init','-q','-b','main')
      git('-c','user.name=Fixture','-c','user.email=test@example.invalid','commit','--allow-empty','-qm','Fixture')
      git('remote','add','origin','.')
    }
    assert.deepEqual(call('checkout','list'),[])
    assert.equal(typeof call('checkout','add','atlas',cwd,'--base','main','--proving','proving'),'object')
    console.log(call('checkout','list').map(c=>[c.name,realpathSync(c.path)===realpathSync(cwd),c.base,c.proving,c.role]))
    writeFileSync(join(cwd,'body'),'Review marker')
    const ticket=call('issue','add','atlas','Review','--body-file','body')
    const comment=()=>call('issue','comment','atlas','1','Second marker','--unless-landing')
    console.log(shape(ticket),comment().delivery)
    console.log(call('issue','list','atlas').map(shape))
    console.log(shape(call('issue','show','atlas','1','--brief')))
    const report=call('issue','show','atlas','1')
    console.log(report.body.includes('Review marker'),report.comments.map(c=>c.text))
    if(real)call('issue','close','atlas','1')
    else writeFileSync(env.FACTORIUM_DB,JSON.stringify([{...report,status:process.env.TRUEFIT_FAULT}]))
    console.log(comment(),call('issue','list','atlas','--closed').map(shape))
  }
} finally {
  rmSync(cwd,{recursive:true,force:true})
}
