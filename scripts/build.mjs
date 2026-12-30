import {execFileSync} from 'node:child_process';
import {mkdirSync, copyFileSync, readFileSync, writeFileSync, readdirSync, existsSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
import {homedir} from 'node:os';
import {join, relative} from 'node:path';
const root=fileURLToPath(new URL('../',import.meta.url));
const {version}=JSON.parse(readFileSync(join(root,'package.json'),'utf8'));
const moduleVersion=readFileSync(join(root,'moon.mod'),'utf8').match(/^version\s*=\s*"([^"]+)"\s*$/m)?.[1];
if(moduleVersion!==version)throw new Error('moon.mod and package.json must have the same version');
const moonVersion=execFileSync('moon',['version','--all'],{cwd:root,encoding:'utf8'}).trim();
console.log(moonVersion);
execFileSync('moon',['build','--target','js','--release','--deny-warn'],{cwd:root,stdio:'inherit'});
const web=join(root,'web');mkdirSync(web,{recursive:true});
copyFileSync(join(root,'_build/js/release/build/bridge/bridge.js'),join(web,'moonmarklint.mjs'));
copyFileSync(join(root,'LICENSE'),join(web,'LICENSE.txt'));
const core=join(process.env.MOON_HOME||join(homedir(),'.moon'),'lib/core');
const notices=[];
function collect(dir,filter) {
  for(const entry of readdirSync(dir,{withFileTypes:true}).sort((a,b)=>a.name.localeCompare(b.name))) {
    if(entry.isSymbolicLink()) continue;
    const path=join(dir,entry.name);
    if(entry.isDirectory()) collect(path,filter);
    else if(filter(entry.name)) notices.push(`\n===== ${relative(root,path).replaceAll('\\','/')} =====\n${readFileSync(path,'utf8')}\n`);
  }
}
for(const path of [join(root,'NOTICE'),join(core,'LICENSE'),join(core,'NOTICE')]) {
  if(!existsSync(path)) throw new Error(`Missing license notice: ${path}`);
  notices.push(`\n===== ${path===join(root,'NOTICE')?'MoonMarkLint NOTICE':`MoonBit core ${path.split(/[\\/]/).at(-1)}`} =====\n${readFileSync(path,'utf8')}\n`);
}
collect(join(root,'licenses'),()=>true);
collect(join(root,'.mooncakes'),name=>/^(?:LICENSE|NOTICE|COPYING|UNICODE-LICENSE)(?:\.|$|-)/i.test(name));
writeFileSync(join(web,'THIRD-PARTY-NOTICES.txt'),notices.join(''));
let sourceCommit=null,dirty=null;
try {
  sourceCommit=execFileSync('git',['rev-parse','HEAD'],{cwd:root,encoding:'utf8',stdio:['ignore','pipe','ignore']}).trim();
  dirty=!!execFileSync('git',['status','--porcelain'],{cwd:root,encoding:'utf8'}).trim();
} catch { /* Source archives need no git executable. */ }
const sha256=b=>createHash('sha256').update(b).digest('hex');
writeFileSync(join(web,'build-info.json'),JSON.stringify({version,referenceVersion:'0.42.2',moonVersion,sourceCommit,dirty,engineSha256:sha256(readFileSync(join(web,'moonmarklint.mjs'))),noticesSha256:sha256(readFileSync(join(web,'THIRD-PARTY-NOTICES.txt')))},null,2)+'\n');
console.log('Built native MoonBit engine and resolved dependency notices.');
