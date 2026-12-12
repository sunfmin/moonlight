// Disposable Factorium CLI contract for the packaged browser tests.
const fs=require('node:fs')
const assert=require('node:assert/strict')
const file=process.env.FACTORIUM_DB
assert.equal(file,require('node:path').join(process.cwd(),'tracker.json'))
const tickets=JSON.parse(fs.readFileSync(file))
const [group,verb,checkout,arg,...options]=process.argv.slice(2)
assert.equal(group,'issue')
const list=tickets.filter(t=>t.checkout===checkout)
const ticket=list.find(t=>t.number===Number(arg))
function answer(value) {console.log(JSON.stringify(value))}
function refuse(code) {
  console.error(JSON.stringify({error:{code,message:'/private/tracker/secret'}}))
  process.exit(1)
}
function save() {
  fs.writeFileSync(file+'.new',JSON.stringify(tickets))
  fs.renameSync(file+'.new',file)
  if(fs.existsSync('lose-'+verb)) {
    fs.unlinkSync('lose-'+verb)
    process.exit(1)
  }
}
switch(verb) {
case 'list':
  answer(list.filter(t=>arg==='--closed'||t.status!=='closed'))
  break
case 'show':
  assert(ticket && ticket.number!==1,'unrelated issue queried')
  answer(ticket)
  break
case 'add': {
  assert.equal(options[0],'--body-file')
  const body=fs.readFileSync(options[1],'utf8')
  const created={number:list.length+1,checkout,title:arg,status:'ready',body,comments:[],worker:null}
  tickets.push(created)
  save()
  answer(created)
  break
}
case 'comment':
  assert.equal(options[1],'--unless-landing')
  if(['closed','landing','waiting_for_human'].includes(ticket.status))refuse(ticket.status)
  ticket.comments.push({text:options[0],by:'owner',at:Date.now()})
  save()
  answer({delivery:ticket.worker?'submitted':'none'})
  break
default: assert.fail(verb)
}
