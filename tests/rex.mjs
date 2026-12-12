// Optional integration run against a new session on the local Rex server.
import {execFileSync,spawn} from 'node:child_process'
import {once} from 'node:events'
import {createServer} from 'node:net'
import {setTimeout as delay} from 'node:timers/promises'
import assert from 'node:assert/strict'

export async function throughRex(browser,url) {
  const local=createServer().listen(0,'127.0.0.1')
  await once(local,'listening')
  const port=local.address().port
  local.close()
  await once(local,'close')
  const rex=(...args)=>execFileSync('rex',args,{encoding:'utf8',timeout:15000}).trim()
  const session=rex('session','new','--shell=none','--','/bin/sleep','180')
  let forward
  try {
    forward=spawn('rex',['forward','new','--session',session,'-L',
      port+':127.0.0.1:'+new URL(url).port],{stdio:'inherit'})
    const forwarded='http://127.0.0.1:'+port
    let ready=false
    for(let i=0;i<100 && forward.exitCode===null;i++) {
      await delay(100)
      try {
        ready=(await fetch(forwarded+'/library',{signal:AbortSignal.timeout(2000)})).ok
        if(ready) break
      } catch {}
    }
    assert(ready,'Rex forward did not start')
    const page=await browser.newPage({viewport:{width:390,height:844},hasTouch:true})
    await page.goto(forwarded)
    await page.locator('.leaf').first().tap({timeout:5000})
    await page.waitForSelector('.paper img')
    assert.equal(await page.innerText('.notes h2'),'Lake')
    await page.close()
    console.log('Isolated Rex loopback forward passed in touch Chrome')
  } finally {
    if(forward && forward.exitCode===null) {
      const stopped=once(forward,'exit')
      forward.kill('SIGINT')
      await stopped
    }
    rex('session','kill',session)
  }
}
