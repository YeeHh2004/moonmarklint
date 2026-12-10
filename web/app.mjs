const $=id=>document.getElementById(id);
const source=$('source'),config=$('config');
const example='# A better README\n\nA small example with a few things to improve.  \n\n##Getting started\n\n* install the package\n- try the example\n\nRead more at https://example.com.\n\n![ ](preview.png)\n';
let worker=new Worker(new URL('./worker.mjs',import.meta.url),{type:'module'}),id=0,lastResult,previous,timeout,ready=false,filename='document.md';
const descriptions=new Map();
function status(message,error=false){$('status').textContent=message;$('status').style.color=error?'#ad653d':'';}
function lines(){return source.value.split(/\r\n?|\n/);}
function busy(value){$('engine-state').textContent=value?'Checking…':'MoonBit engine · ready';}
function render(result){
  lastResult=result;$('findings').replaceChildren();
  $('line-count').textContent=`${lines().length} lines`;
  if(!result.ok){$('result-state').textContent=`${result.error.kind}: ${result.error.message}`;$('count').textContent='!';$('fix').disabled=true;status('Check your configuration or source.',true);return;}
  const findings=result.findings||[];$('count').textContent=String(findings.length);
  $('result-state').textContent=findings.length?`${findings.length} issue${findings.length===1?'':'s'} to review.`:'All clear. No issues found with this configuration.';
  $('fix').disabled=!findings.some(f=>f.fix);$('download').disabled=false;
  for(const f of findings){
    const li=document.createElement('li'),button=document.createElement('button');button.type='button';
    const top=document.createElement('span');top.className='issue-top';
    const rule=document.createElement('span');rule.className='issue-rule';rule.textContent=f.rule;top.append(rule);
    if(f.fix){const tag=document.createElement('span');tag.className='issue-fix';tag.textContent='FIX AVAILABLE';top.append(tag);}
    const location=document.createElement('span');location.className='issue-location';location.textContent=`Ln ${f.line}, Col ${f.column}`;top.append(location);button.append(top);
    const title=document.createElement('span');title.className='issue-title';title.textContent=descriptions.get(f.rule)||f.rule;button.append(title);
    if(f.detail||f.context){const detail=document.createElement('div');detail.className='issue-detail';detail.textContent=f.detail||f.context;button.append(detail);}
    button.addEventListener('click',()=>{
      const parts=lines();let offset=0;for(let i=0;i<f.line-1;i++)offset+=parts[i].length+1;
      offset+=f.column-1;source.focus();source.setSelectionRange(offset,offset+Math.max(1,f.length));source.scrollTop=Math.max(0,(f.line-5)*23);
    });li.append(button);$('findings').append(li);
  }
  status(result.converged===false?'Some fixes need another review. Remaining issues are shown.':result.passes?`Applied ${result.applied} fixes in ${result.passes} passes. Review the updated document.`:'Your document is never uploaded.');
}
function request(op='lint'){
  clearTimeout(timeout);if(!ready)return;
  let settings;
  try{settings=JSON.parse(config.value);if(!settings||Array.isArray(settings)||typeof settings!=='object')throw new Error('Configuration must be an object');}
  catch(error){render({ok:false,error:{kind:'InvalidConfig',message:error.message}});return;}
  const current=++id;busy(true);
  worker.postMessage({id:current,request:{op,source:source.value,config:settings,noInlineConfig:!$('inline').checked}});
  if(op==='fix')previous=source.value;
}
worker.onmessage=({data})=>{
  if(data.id!==id)return;
  const r=data.result;
  if(r.rules){for(const rule of r.rules)descriptions.set(rule.id,rule.description);ready=true;busy(false);request();return;}
  if(r.ok&&typeof r.source==='string'&&r.source!==source.value){source.value=r.source;$('undo').disabled=false;}
  busy(false);render(r);
};
worker.onerror=()=>{ready=false;busy(false);$('engine-state').textContent='Engine unavailable';render({ok:false,error:{kind:'LoadError',message:'Build the project and serve web/ over HTTP. See the README for instructions.'}});};
source.value=example;$('line-count').textContent=`${lines().length} lines`;
worker.postMessage({id,request:{op:'rules'}});
function changed(){id++;$('fix').disabled=true;lastResult=null;$('line-count').textContent=`${lines().length} lines`;clearTimeout(timeout);timeout=setTimeout(()=>request(),220);}
for(const element of[source,config,$('inline')])element.addEventListener('input',changed);
$('check').addEventListener('click',()=>request());$('fix').addEventListener('click',()=>request('fix'));
$('undo').addEventListener('click',()=>{if(previous===undefined)return;source.value=previous;previous=undefined;$('undo').disabled=true;request();});
$('sample').addEventListener('click',()=>{previous=source.value;source.value=example;filename='example.md';$('undo').disabled=false;request();});
$('open').addEventListener('click',()=>$('file').click());
$('file').addEventListener('change',async()=>{
  const file=$('file').files[0];if(!file)return;
  try{if(file.size>8*1024*1024)throw new Error('File exceeds 8 MiB');const text=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(await file.arrayBuffer());previous=source.value;source.value=text;filename=file.name;$('undo').disabled=false;request();}
  catch(error){status(error.message,true);}finally{$('file').value='';}
});
$('download').addEventListener('click',()=>{const url=URL.createObjectURL(new Blob([source.value],{type:'text/markdown;charset=utf-8'}));const link=document.createElement('a');link.href=url;link.download=filename;link.click();setTimeout(()=>URL.revokeObjectURL(url),1000);});
fetch('./build-info.json').then(r=>{if(!r.ok)throw new Error();return r.json();}).then(info=>{$('build').textContent=`v${info.version} · markdownlint ${info.referenceVersion} target · ${info.sourceCommit?.slice(0,7)||'source build'}`;}).catch(()=>{$('build').textContent='Source build · see README for verification';});
