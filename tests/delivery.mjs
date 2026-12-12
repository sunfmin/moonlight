import {writeFileSync} from 'node:fs'
import {join} from 'node:path'
import assert from 'node:assert/strict'

export async function delivery({cwd,cli,env,start,stop,open,images}) {
  // No path to a real tracker even if the stand-in is absent.
  env.PATH=cwd
  env.MOONLIGHT_DB=join(cwd,"reviewer's store.db")
  env.FACTORIUM_DB=join(cwd,"tracker.json")
  writeFileSync(join(cwd,'lake.png'),images[0])
  cli('ingest','Field Notes','--shot','Lake=lake.png')
  cli('bind','Field Notes','atlas')
  await start()
  const page=await open(1280)
  await page.locator('.leaf').first().click()
  await page.click('.add')
  await page.fill('.editor input','Raise the title')
  await page.click('.submit')
  await page.waitForSelector('.note')
  await page.waitForSelector('.failure')
  assert.match(cli('feedback').versions[0].annotations[0].failure,/Factorium/)
  await stop()
}
