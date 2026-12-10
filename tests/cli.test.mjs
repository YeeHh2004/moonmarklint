import test from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync,spawn} from 'node:child_process';
import {mkdtempSync,writeFileSync,readFileSync,mkdirSync,rmSync,symlinkSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join,resolve,dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
const cli=fileURLToPath(new URL('../cli/moonmarklint.mjs',import.meta.url));
const run=(args,input)=>spawnSync(process.execPath,[cli,...args],{input,encoding:Buffer.isBuffer(input)?undefined:'utf8',timeout:30000});

test('CLI checks files, directories and JSON output deterministically',()=>{
  const directory=mkdtempSync(join(tmpdir(),'moonmarklint-cli-'));
  try{
    const nested=join(directory,'docs');mkdirSync(nested);writeFileSync(join(nested,'b.md'),'# B\n');writeFileSync(join(directory,'a.md'),'# A\n\n### C\n');writeFileSync(join(directory,'skip.txt'),'# T\n');
    let result=run(['--format','json',directory]);assert.equal(result.status,1,result.stderr);
    const report=JSON.parse(result.stdout);assert.deepEqual(report.files.map(f=>f.path),[join(directory,'a.md'),join(nested,'b.md')]);
    assert.ok(report.files[0].findings.some(f=>f.rule==='MD001'));assert.equal(report.summary.files,2);
    result=run(['--config',join(directory,'missing.json'),directory]);assert.equal(result.status,2);assert.equal(result.stdout,'');
    assert.equal(run(['--help']).status,0);assert.match(run(['--rules']).stdout,/"MD060"/);
  }finally{assert.equal(dirname(resolve(directory)),resolve(tmpdir()));rmSync(directory,{recursive:true,force:true});}
});

test('CLI fixes regular files, preserves CRLF and supports stdin',()=>{
  const directory=mkdtempSync(join(tmpdir(),'moonmarklint-fix-'));
  try{
    const file=join(directory,'source.md'),config=join(directory,'config.json');writeFileSync(file,'#  Title\r\n\r\nText.   \r\n');writeFileSync(config,JSON.stringify({default:false,MD019:true,MD009:true}));
    let result=run(['--fix','--config',config,file]);assert.equal(result.status,0,result.stderr);assert.equal(readFileSync(file,'utf8'),'# Title\r\n\r\nText.\r\n');assert.match(result.stdout,/2 fix/);
    result=run(['--stdin','--format','json','--config',config],'#  Title\n');assert.equal(result.status,1);assert.equal(JSON.parse(result.stdout).files[0].findings[0].rule,'MD019');
    result=run(['--stdin','--fix','--config',config],'#  Title\n');assert.equal(result.status,0,result.stderr);assert.equal(result.stdout,'# Title\n');
  }finally{assert.equal(dirname(resolve(directory)),resolve(tmpdir()));rmSync(directory,{recursive:true,force:true});}
});

test('CLI rejects malformed UTF-8, bounded input and symlinks without mutation',t=>{
  const directory=mkdtempSync(join(tmpdir(),'moonmarklint-safe-'));
  try{
    const file=join(directory,'source.md'),link=join(directory,'link.md');
    for(const bytes of[Buffer.from([0xff]),Buffer.from([0xe4,0xb8])]){writeFileSync(file,bytes);const result=run([file]);assert.equal(result.status,2);assert.deepEqual(readFileSync(file),bytes);}
    writeFileSync(file,Buffer.alloc(8*1024*1024+1,32));let result=run([file]);assert.equal(result.status,2);assert.match(result.stderr,/exceeds/);
    writeFileSync(file,'# H\n');try{symlinkSync(file,link,'file');}catch(error){if(['EPERM','EACCES','ENOSYS'].includes(error.code)){t.skip('Symlinks unavailable');return;}throw error;}
    result=run([link]);assert.equal(result.status,2);assert.match(result.stderr,/Symbolic links/);assert.equal(readFileSync(file,'utf8'),'# H\n');
  }finally{assert.equal(dirname(resolve(directory)),resolve(tmpdir()));rmSync(directory,{recursive:true,force:true});}
});

test('CLI tolerates a consumer closing stdout',async()=>{
  const child=spawn(process.execPath,[cli,'--rules'],{stdio:['ignore','pipe','pipe']});let stderr='';child.stderr.on('data',c=>stderr+=c);child.stdout.destroy();
  const result=await new Promise((resolve,reject)=>{child.once('error',reject);child.once('close',(code,signal)=>resolve({code,signal}));});
  assert.ok(result.code===0||result.signal);assert.doesNotMatch(stderr,/EPIPE|stack/i);
});
