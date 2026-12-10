import {readFileSync,mkdirSync,writeFileSync} from 'node:fs';
import {isDeepStrictEqual} from 'node:util';
import {process as nativeProcess} from '../web/moonmarklint.mjs';
const oracle=JSON.parse(readFileSync(new URL('../tests/fixtures/markdownlint/oracle.json',import.meta.url),'utf8'));
const diffs=[],rules={};let passed=0,fixPassed=0;
for(const c of oracle.cases) {
  let actual;
  try {actual=JSON.parse(nativeProcess(JSON.stringify({op:'lint',source:c.source,config:c.config,noInlineConfig:c.options.noInlineConfig})));}
  catch(error) {actual={ok:false,error:{message:String(error)}};}
  if(actual.ok&&isDeepStrictEqual(actual.findings,c.expected)) passed++;
  else diffs.push({id:c.id,stage:'lint',error:actual.error,expected:c.expected,actual:actual.findings});
  const ids=new Set([...c.expected.map(f=>f.rule),...(actual.findings||[]).map(f=>f.rule)]);
  for(const id of ids) {
    const state=rules[id]??={cases:0,passed:0};state.cases++;
    if(actual.ok&&isDeepStrictEqual(actual.findings.filter(f=>f.rule===id),c.expected.filter(f=>f.rule===id))) state.passed++;
  }
  // Independently verify fix application against upstream's own diagnostics.
  let fixed;
  try { fixed=JSON.parse(nativeProcess(JSON.stringify({op:'applyFixes',source:c.source,findings:c.expected}))); }
  catch(error) { fixed={ok:false,error:{message:String(error)}}; }
  const expectedFixed=c.fixed;
  if(fixed.ok&&fixed.source===expectedFixed) fixPassed++;
  else diffs.push({id:c.id,stage:'applyFixes',error:fixed.error,expected:expectedFixed,actual:fixed.source});
}
mkdirSync(new URL('../dist/',import.meta.url),{recursive:true});
const summary={cases:oracle.cases.length,lintPassed:passed,fixPassed,rules};
writeFileSync(new URL('../dist/differential-results.json',import.meta.url),JSON.stringify({...summary,diffs},null,2)+'\n');
console.log(JSON.stringify(summary,null,2));
console.log(`Differences saved to dist/differential-results.json (${diffs.length})`);
if(diffs.length&&!process.argv.includes('--report-only')) process.exitCode=1;
