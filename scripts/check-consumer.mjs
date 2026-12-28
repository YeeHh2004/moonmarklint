import {mkdtempSync,cpSync,writeFileSync,readFileSync,rmSync,readdirSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join,resolve,dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
import {execFileSync} from 'node:child_process';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
const root=fileURLToPath(new URL('../',import.meta.url)).replaceAll('\\','/');
const version=JSON.parse(readFileSync(join(root,'package.json'),'utf8')).version;
const workspace=mkdtempSync(join(tmpdir(),'moonmarklint-consumer-')),consumer=join(workspace,'consumer');
const registry=process.argv.includes('--registry');
try{
  cpSync(new URL('../examples/consumer/',import.meta.url),consumer,{recursive:true,filter:source=>!/[\\/](_build|\.mooncakes)([\\/]|$)/.test(source)});
  const run=args=>execFileSync('moon',args,{cwd:consumer,encoding:'utf8',stdio:['ignore','pipe','inherit']});
  if(registry){
    writeFileSync(join(consumer,'moon.mod'),`name = "moonmarklint-examples/consumer"\n\nversion = "${version}"\n`);
    run(['add',`YeeHh2004/moonmarklint@${version}`]);run(['build','--target','js']);process.stdout.write(run(['tree']));
    const downloaded=join(consumer,'.mooncakes','YeeHh2004','moonmarklint');
    assert.match(readFileSync(join(downloaded,'moon.mod'),'utf8'),new RegExp(`version\\s*=\\s*"${version.replaceAll('.','\\.')}"`));
    // A published version is immutable even when main has newer fixes.
    const names = dir => readdirSync(dir).filter(name => /\.mbti?$/.test(name)).sort();
    const digest = (dir, name) => createHash('sha256')
      .update(readFileSync(join(dir,name),'utf8').replaceAll('\r\n','\n')).digest('hex');
    const manifest = new URL(`./published-${version}.json`, import.meta.url);
    const expected = version === '0.1.0'
      ? JSON.parse(readFileSync(manifest,'utf8')).hashes
      : Object.fromEntries(names(root).map(name => [name,digest(root,name)]));
    assert.deepEqual(names(downloaded), Object.keys(expected).sort(), 'Published source inventory');
    for (const [name, hash] of Object.entries(expected)) {
      assert.equal(digest(downloaded,name),hash,`Published source: ${name}`);
    }
  }else writeFileSync(join(workspace,'moon.work'),`members = [\n  ${JSON.stringify(root)},\n  "consumer",\n]\n`);
  run(['fmt','--check']);
  for(const target of ['js','wasm-gc']){
    process.stdout.write(run(['check','--target',target,'--deny-warn']));process.stdout.write(run(['build','--target',target,'--deny-warn']));
    assert.equal(run(['run','.', '--target',target]).trim().replaceAll('\r\n','\n'),'MD009:1:6\nText.');
  }
  console.log(`${registry?'Public registry':'Local workspace'} consumer verified on JS and Wasm GC.`);
}finally{assert.equal(dirname(resolve(workspace)),resolve(tmpdir()));rmSync(workspace,{recursive:true,force:true});}
