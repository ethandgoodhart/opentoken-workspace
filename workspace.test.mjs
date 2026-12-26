// Rehearse a full connection, one project and one receipt locally. Both
// commands and the server are test doubles. The test has no network or login.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, writeFileSync, rmSync, readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { tmpdir } from 'node:os'
import { spawnSync } from 'node:child_process'

const mock = `
import { appendFileSync } from 'node:fs'
const project={id:"test", model:process.env.MODEL, instructions:"Use the sample", input:JSON.stringify({previous:""}), budget:200}
let finished=0, claimed=false
const modern=process.env.TEST_EDITS==="yes"
globalThis.fetch=async(url,req)=>{
  if(url!=='https://opentoken2.vercel.app/api/host?mode=workspace')throw Error('unexpected server')
  const body=JSON.parse(req.body)
  appendFileSync(process.env.TEST_LOG,JSON.stringify(body)+'\\n')
  if(body.op==='start'){
    if(body.prototypeVersion!==1||body.once) throw Error('expected a reusable connection')
    return Response.json({code:'ABCDABCDABCD',token:'test-only',...(modern?{prototypeVersion:1}:{})})
  }
  if(req.headers.Authorization!=='Bearer test-only')throw Error('missing connection')
  if(body.op==='next'){
    if(finished===(modern?3:1)){process.emit("SIGINT");return Response.json({paired:true})}
    if(claimed)throw Error('repeated job')
    claimed=true
    const job=modern&&finished<2
      ? {...project,once:true,prototype:true,idea:'tiny-golf',id:(finished?'b':'a').repeat(36)}
      : project
    return Response.json({paired:true,job})
  }
  if(body.op==='finish'){claimed=false;finished++}
  return Response.json({})
}
`
for (const edits of [false, true])
  for (const name of ['codex', 'claude'])
    test(
      name +
        (edits
          ? ' runs two reviewed edits and stays connected for a normal job'
          : ' supports an older server'),
      () => {
        const temp = mkdtempSync(join(tmpdir(), 'opentoken-check-'))
        try {
          const result = join(temp, 'requests')
          const boot = join(temp, 'boot.mjs')
          writeFileSync(boot, mock)
          const cli = `#!${process.execPath}
const args=process.argv.slice(2)
if(args.includes('--version')) process.exit(0)
const claude=${name === 'claude'}
if(args.includes('status')){
  console.log(claude?JSON.stringify({loggedIn:true,authMethod:'claude.ai'}):'Logged in using ChatGPT')
  process.exit(0)
}
if(process.env.TEST_PRIVATE || process.env.TEST_LOG || process.env.OPENAI_API_KEY || process.env.ANTHROPIC_API_KEY)process.exit(4)
const html='<html><body>Local result</body></html>'
const usage={input_tokens:50,output_tokens:17}
process.stdin.resume()
process.stdin.on("end",()=>{
 console.error('private terminal message')
 if(claude){
   console.log(JSON.stringify({type:'assistant',message:{id:'assistant',usage}}))
   console.log(JSON.stringify({type:'result',usage,result:html}))
 }else{
   console.log(JSON.stringify({type:'item.completed',item:{type:'agent_message',text:html}}))
   console.log(JSON.stringify({type:'turn.completed',usage:{...usage,cached_input_tokens:20}}))
 }
})
`
          writeFileSync(join(temp, name), cli, { mode: 0o700 })
          const script = resolve('workspace.mjs')
          const run = spawnSync(process.execPath, ['--import', boot, script, name], {
            cwd: temp,
            encoding: 'utf8',
            timeout: 12000,
            env: {
              HOME: temp,
              PATH: temp,
              TMPDIR: temp,
              TEST_LOG: result,
              TEST_EDITS: edits ? 'yes' : 'no',
              MODEL: name === 'claude' ? 'claude-test' : 'gpt-5-test',
              TEST_PRIVATE: 'private',
              OPENAI_API_KEY: 'fake',
              ANTHROPIC_API_KEY: 'fake',
            },
          })
          assert.equal(run.status, 0, run.stderr)
          const log = readFileSync(result, 'utf8')
          assert.ok(!log.includes('private terminal message'))
          const events = log
            .trim()
            .split('\n')
            .map((row) => JSON.parse(row))
          assert.equal(events.filter((e) => e.op === 'start').length, 1)
          assert.equal(events.filter((e) => e.op === 'finish').length, edits ? 3 : 1)
          assert.equal(events.at(-1).op, 'leave')
          const delivery = events.find((e) => e.op === 'finish')
          assert.equal(delivery.source, '<html><body>Local result</body></html>')
          assert.equal(delivery.receipt.final, true)
          assert.equal(delivery.receipt.total, 67)
          assert.equal(delivery.receipt.read, name === 'codex' ? 20 : 0)
          assert.equal(delivery.receipt.input, name === 'codex' ? 30 : 50)
        } finally {
          rmSync(temp, { force: true, recursive: true })
        }
      },
    )
