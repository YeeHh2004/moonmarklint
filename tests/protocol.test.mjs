import test from 'node:test';
import assert from 'node:assert/strict';
import {process as nativeProcess} from '../web/moonmarklint.mjs';
import manifest from '../package.json' with {type: 'json'};
const run=request=>JSON.parse(nativeProcess(JSON.stringify(request)));

test('protocol exposes the frozen rule registry',()=>{
  const result=run({op:'rules'});
  assert.equal(result.version, manifest.version);
  assert.equal(result.ok,true);assert.equal(result.referenceVersion,'0.42.2');
  assert.equal(result.rules.length,53);assert.equal(new Set(result.rules.map(r=>r.id)).size,53);
  assert.deepEqual(result.rules[0].aliases,['heading-increment']);
});

test('protocol lints aliases, tags, severity and inline controls',()=>{
  const source='# One\n\n### Three\n\nhttps://example.com\n<!-- markdownlint-disable-next-line MD034 -->\nhttps://ignored.example\n';
  const result=run({op:'lint',source,config:{default:false,headings:true,MD034:{severity:'warning'}}});
  assert.equal(result.ok,true);
  assert.ok(result.findings.some(f=>f.rule==='MD001'&&f.line===3));
  assert.deepEqual(result.findings.filter(f=>f.rule==='MD034').map(f=>f.line),[5]);
  assert.equal(result.severities.MD034,'warning');
  assert.equal(run({op:'lint',source,config:{default:false,MD034:true},noInlineConfig:true}).findings.filter(f=>f.rule==='MD034').length,2);
});

test('fix protocol converges and can apply frozen reference findings',()=>{
  const source='#  Title\r\n\r\nText.   \r\n';
  const fixed=run({op:'fix',source,config:{default:false,MD019:true,MD009:true}});
  assert.equal(fixed.ok,true);assert.equal(fixed.converged,true);assert.ok(fixed.applied>=2);
  assert.equal(fixed.source,'# Title\r\n\r\nText.\r\n');
  assert.deepEqual(fixed.findings,[]);
  const applied=run({op:'applyFixes',source:'a  \n',findings:[{line:1,fix:{line:1,column:2,delete_count:2,insert_text:''}}]});
  assert.deepEqual({ok:applied.ok,source:applied.source,applied:applied.applied},{ok:true,source:'a\n',applied:1});
});

test('protocol rejects malformed requests, duplicate JSON keys and unsafe configuration',()=>{
  assert.equal(run({op:'unknown',source:''}).error.kind,'InvalidRequest');
  assert.equal(run({op:'lint',source:'',config:[]}).error.kind,'InvalidConfig');
  assert.equal(run({op:'lint',source:'x',config:{MD044:{names:['x'],ignored_pattern:'['}}}).error.kind,'InvalidConfig');
  assert.equal(JSON.parse(nativeProcess('{"op":"lint","source":"x","source":"y"}')).error.kind,'InvalidRequest');
});

test('transport bounds source and request size without returning partial data',()=>{
  const source='x'.repeat(2*1024*1024+1);
  const result=run({op:'lint',source});assert.equal(result.ok,false);assert.equal(result.error.kind,'InvalidInput');
  const request=' '.repeat(12*1024*1024+1);
  const text=nativeProcess(request);assert.ok(text.length<1024);assert.equal(JSON.parse(text).error.kind,'InvalidInput');
});

test('external fix batches reject partial emoji without returning edited text',()=>{
  const result = run({
    op: 'applyFixes',
    source: 'A😀B\r\n',
    findings: [
      {line:1, fix:{line:1, column:4, delete_count:1, insert_text:'!'}},
      {line:1, fix:{line:1, column:2, delete_count:1, insert_text:''}}
    ]
  });
  assert.equal(result.ok, false);
  assert.equal(result.error.kind, 'InvalidFix');
  assert.equal(Object.hasOwn(result, 'source'), false);
});
