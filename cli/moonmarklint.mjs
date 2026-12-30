#!/usr/bin/env node
// Thin filesystem/stdio host. Markdown parsing, all rules and fixes are MoonBit.
import {open,readFile,readdir,lstat,realpath,rename,unlink,chmod} from 'node:fs/promises';
import {resolve,join,dirname,basename,extname} from 'node:path';
import {randomBytes} from 'node:crypto';
import manifest from '../package.json' with {type: 'json'};
const {version} = manifest;
const MAX_BYTES=8*1024*1024;
const ignored=new Set(['.git','.mooncakes','node_modules','_build','target','dist']);
const help=`MoonMarkLint ${version} — native MoonBit Markdown diagnostics

Usage: node cli/moonmarklint.mjs [options] FILE_OR_DIRECTORY...
       node cli/moonmarklint.mjs --stdin [--fix] [options]

  --config PATH      JSON rule configuration (IDs, aliases, tags)
  --fix              Apply safe fixes; lint again until stable (up to 10 passes)
  --format text|json Diagnostic output (default: text)
  --stdin            Read UTF-8 Markdown from standard input
  --no-inline-config Ignore markdownlint control comments
  --rules            Print the 53 frozen built-in rule definitions as JSON
  --version          Print version
  --help             Print this help
  --                 Treat remaining arguments as literal paths

Directories include .md/.markdown files recursively and skip common build folders.
Exit codes: 0 clean/warnings only; 1 lint errors remain; 2 input/config/I/O error.
With --stdin --fix --format text, stdout is fixed Markdown; diagnostics go to stderr.
Source limit: 2,097,152 UTF-16 code units; UTF-8 reads are bounded at 8 MiB.
`;
for(const stream of [process.stdout,process.stderr]) stream.on('error',error=>{
  if(error.code==='EPIPE') process.exit(0);
  else { process.exitCode=2; }
});
function fail(message){throw new Error(message);}
async function boundedRead(path,max=MAX_BYTES) {
  const file=await open(path,'r');
  try {
    const stat=await file.stat();
    if(!stat.isFile()) fail(`Not a regular file: ${path}`);
    const bytes=Buffer.alloc(Math.min(stat.size+1,max+1));
    let length=0;
    while(length<bytes.length) {
      const {bytesRead}=await file.read(bytes,length,bytes.length-length,null);
      if(!bytesRead) break;length+=bytesRead;
    }
    if(length>max||stat.size>max) fail(`File exceeds ${max} bytes: ${path}`);
    // Detect growth after stat without an unbounded read.
    const extra=Buffer.alloc(1);
    if((await file.read(extra,0,1,null)).bytesRead) fail(`File changed or exceeds read limit: ${path}`);
    const original=bytes.subarray(0,length);
    const text=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(original);
    return {original,text,stat};
  } finally {await file.close();}
}
async function stdinRead() {
  const chunks=[];let length=0;
  for await(const chunk of process.stdin) {
    length+=chunk.length;if(length>MAX_BYTES) fail('Standard input exceeds 8 MiB');chunks.push(chunk);
  }
  return new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(Buffer.concat(chunks));
}
async function expand(paths) {
  const result=[],seen=new Set();
  async function visit(path,explicit=false) {
    const stat=await lstat(path);
    if(stat.isSymbolicLink()) {if(explicit) fail(`Symbolic links are not accepted: ${path}`);return;}
    if(stat.isDirectory()) {
      for(const e of (await readdir(path,{withFileTypes:true})).sort((a,b)=>a.name<b.name?-1:a.name>b.name?1:0)) {
        if(e.isDirectory()&&ignored.has(e.name)) continue;
        if(e.isDirectory()||e.isFile()&&['.md','.markdown'].includes(extname(e.name).toLowerCase())) await visit(join(path,e.name));
      }
    } else if(stat.isFile()) {
      const canonical=await realpath(path);if(!seen.has(canonical)) {seen.add(canonical);result.push(path);}
    } else if(explicit) fail(`Not a regular file or directory: ${path}`);
  }
  for(const path of paths) await visit(resolve(path),true);
  return result;
}
async function atomicWrite(path,input,text) {
  if((await lstat(path)).isSymbolicLink()) fail(`Refusing to replace a symbolic link: ${path}`);
  const now=await boundedRead(path);
  if(!now.original.equals(input.original)) fail(`File changed after linting: ${path}`);
  const temporary=join(dirname(path),`.${basename(path)}.moonmarklint-${randomBytes(8).toString('hex')}.tmp`);
  let file;
  try {
    file=await open(temporary,'wx',input.stat.mode&0o777);
    await file.writeFile(text,'utf8');await file.sync();await file.close();file=null;
    await chmod(temporary,input.stat.mode&0o777);
    // Recheck immediately before replacement; this is not a filesystem lock.
    if(!(await boundedRead(path)).original.equals(input.original)) fail(`File changed before replacement: ${path}`);
    await rename(temporary,path);
  } finally {await file?.close();await unlink(temporary).catch(e=>{if(e.code!=='ENOENT') throw e;});}
}
async function main() {
  const args=process.argv.slice(2),paths=[];
  let fix=false,stdin=false,format='text',configPath,noInlineConfig=false,rules=false,literal=false;
  for(let i=0;i<args.length;i++) {
    const a=args[i];if(literal){paths.push(a);continue;}
    if(a==='--'){literal=true;continue;}
    if(a==='--help'||a==='-h'){process.stdout.write(help);return;}
    if(a==='--version'){process.stdout.write(version+'\n');return;}
    if(a==='--fix'){fix=true;continue;}
    if(a==='--stdin'){stdin=true;continue;}
    if(a==='--rules'){rules=true;continue;}
    if(a==='--no-inline-config'){noInlineConfig=true;continue;}
    if(a==='--config'||a==='--format') {
      const value=args[++i];if(!value) fail(`Missing value for ${a}`);
      if(a==='--config') configPath=value;else format=value;continue;
    }
    if(a.startsWith('-')) fail(`Unknown option: ${a}`);paths.push(a);
  }
  if(!['text','json'].includes(format)) fail('--format must be text or json');
  if(stdin&&paths.length) fail('--stdin cannot be combined with file paths');
  if(!rules&&!stdin&&!paths.length) fail('Specify a Markdown file, directory, or --stdin. Use --help for usage.');
  let engine;
  try {engine=(await import('../web/moonmarklint.mjs')).process;}
  catch(e) {if(e.code==='ERR_MODULE_NOT_FOUND') fail('Compiled engine missing. Run npm ci, then npm run build with MoonBit and Python 3 installed.');throw e;}
  const invoke=request=>{
    const result=JSON.parse(engine(JSON.stringify(request)));
    if(!result.ok) fail(`${result.error.kind}: ${result.error.message}`);return result;
  };
  if(rules){process.stdout.write(JSON.stringify(invoke({op:'rules'}),null,2)+'\n');return;}
  let config={};
  if(configPath) {
    config=JSON.parse((await boundedRead(resolve(configPath),1024*1024)).text);
    if(config===null||Array.isArray(config)||typeof config!=='object') fail('Configuration must be a JSON object');
  }
  const files=stdin?['<stdin>']:await expand(paths);
  if(!files.length) fail('No Markdown files found');
  const reports=[];let errors=0,warnings=0,applied=0;
  for(const path of files) {
    const input=stdin?{text:await stdinRead()}:await boundedRead(path);
    const result=invoke({op:fix?'fix':'lint',source:input.text,config,noInlineConfig});
    if(fix&&!stdin&&result.source!==input.text) await atomicWrite(path,input,result.source);
    for(const f of result.findings) {if(result.severities[f.rule]==='warning') warnings++;else errors++;}
    applied+=result.applied||0;reports.push({path,...result});
    if(stdin&&fix&&format==='text') process.stdout.write(result.source);
  }
  if(format==='json') process.stdout.write(JSON.stringify({version,files:reports,summary:{files:files.length,errors,warnings,applied}},null,2)+'\n');
  else {
    const output=stdin&&fix?process.stderr:process.stdout;
    for(const r of reports) for(const f of r.findings) {
      output.write(`${r.path}:${f.line}:${f.column} ${r.severities[f.rule]} ${f.rule}${f.detail?` ${f.detail}`:''}${f.context?` [${f.context}]`:''}\n`);
    }
    output.write(`${files.length} file(s), ${errors} error(s), ${warnings} warning(s)${fix?`, ${applied} fix(es) applied`:''}\n`);
  }
  process.exitCode=errors?1:0;
}
main().catch(error=>{process.stderr.write(`MoonMarkLint: ${error.message}\n`);process.exitCode=2;});
