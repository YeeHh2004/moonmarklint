import assert from 'node:assert/strict';
import {mkdir,writeFile} from 'node:fs/promises';
import {chromium} from 'playwright';
import {startServer} from '../scripts/serve.mjs';
const server=await startServer();let browser;let count=0;
const check=(actual,expected,label)=>{assert.deepEqual(actual,expected,label);count++;};
try{
  browser=await chromium.launch({headless:true,...(process.env.BROWSER_CHANNEL?{channel:process.env.BROWSER_CHANNEL}:{})});
  const page=await browser.newPage({viewport:{width:1360,height:1050}});const errors=[];page.on('pageerror',e=>errors.push(e.message));
  await page.goto(`http://127.0.0.1:${server.address().port}`);await page.waitForFunction(()=>document.querySelector('#engine-state')?.textContent.includes('ready'));
  check(await page.locator('#findings li').count()>0,true,'sample diagnostics');
  await page.locator('#source').fill('# Good\n');await page.locator('#check').click();await page.waitForFunction(()=>document.querySelector('#count')?.textContent==='0');check(/All clear/.test(await page.locator('#result-state').textContent()),true,'clean state');
  await page.locator('details.configuration summary').click();await page.locator('#source').fill('#  Title\n\nText.   \n');await page.locator('#config').fill('{"default":false,"MD019":true,"MD009":true}');await page.locator('#check').click();await page.waitForFunction(()=>document.querySelector('#count')?.textContent==='2');
  check(await page.locator('#fix').isEnabled(),true,'fix available');await page.locator('#fix').click();await page.waitForFunction(()=>document.querySelector('#source').value==='# Title\n\nText.\n');check(await page.locator('#count').textContent(),'0','fixed and rechecked');
  await page.locator('#undo').click();await page.waitForFunction(()=>document.querySelector('#source').value.includes('#  Title')&&document.querySelector('#count')?.textContent==='2');check(await page.locator('#count').textContent(),'2','undo and recheck');
  await page.locator('#config').fill('{');await page.locator('#check').click();await page.waitForFunction(()=>document.querySelector('#count')?.textContent==='!');check((await page.locator('#result-state').textContent()).includes('InvalidConfig'),true,'invalid config visible');
  await page.locator('#config').fill('{"default":false,"MD034":true}');await page.locator('#source').fill('https://example.com\n<!-- markdownlint-disable-next-line MD034 -->\nhttps://ignored.example\n');await page.locator('#check').click();await page.waitForFunction(()=>document.querySelector('#count')?.textContent==='1');
  await page.locator('#inline').uncheck();await page.waitForFunction(()=>document.querySelector('#count')?.textContent==='2');check(await page.locator('#count').textContent(),'2','inline switch');
  const download=page.waitForEvent('download');await page.locator('#download').click();check((await download).suggestedFilename(),'document.md','download filename');
  await page.setViewportSize({width:390,height:844});check(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true,'mobile no horizontal overflow');check(errors,[],'no page errors');
  await page.setViewportSize({width:1360,height:1050});
  await page.locator('#sample').click();
  await page.waitForFunction(() => document.querySelector('#source').value.includes('A better README') && document.querySelector('#findings li'));
  const early = await browser.newPage();
  let resumeWorker;
  const workerMayLoad = new Promise(resolve => { resumeWorker = resolve; });
  await early.route('**/worker.mjs', async route => {
    await workerMayLoad;
    await route.continue();
  });
  try {
    await early.goto(`http://127.0.0.1:${server.address().port}`, {waitUntil:'domcontentloaded'});
    await early.waitForFunction(() => document.querySelector('#source').value.includes('A better README'));
    await early.locator('#source').fill('# Early edit\n');
    resumeWorker();
    await early.waitForFunction(() => document.querySelector('#count').textContent === '0', undefined, {timeout:5000});
    check(await early.locator('#source').inputValue(),'# Early edit\n','edits during worker startup');
  } finally {
    resumeWorker();
    await early.close();
  }
  const editor = await browser.newPage();
  try {
    await editor.goto(`http://127.0.0.1:${server.address().port}`);
    await editor.waitForFunction(() => document.querySelector('#engine-state').textContent.includes('ready'));
    const original = await editor.locator('#source').inputValue();
    const bytes = Buffer.from('\uFEFF#  Title\r\n\r\nText.   \r\n');
    await editor.locator('#file').setInputFiles({name:'guide.md', mimeType:'text/markdown', buffer:bytes});
    await editor.waitForFunction(() => document.querySelector('#source').value.includes('#  Title'));
    const save = async () => {
      const pending = editor.waitForEvent('download');
      await editor.locator('#download').click();
      const file = await pending;
      const chunks = [];
      for await (const chunk of await file.createReadStream()) chunks.push(chunk);
      return [file.suggestedFilename(), Buffer.concat(chunks)];
    };
    check(await save(), ['guide.md', bytes], 'download retains UTF-8 BOM and CRLF');
    await editor.locator('#fix').click();
    await editor.waitForFunction(() => document.querySelector('#count').textContent === '0');
    check(await save(), ['guide.md', Buffer.from('\uFEFF# Title\r\n\r\nText.\r\n')], 'fix retains file encoding and line endings');
    await editor.locator('#sample').click();
    await editor.locator('#undo').click();
    check((await save())[0], 'guide.md', 'undo restores document name');
    await editor.locator('#file').setInputFiles({name:'other.md', mimeType:'text/markdown', buffer:Buffer.from('# Another\n')});
    await editor.waitForFunction(() => document.querySelector('#source').value === '# Another\n');
    await editor.locator('#undo').click();
    check(await save(), ['guide.md', Buffer.from('\uFEFF# Title\r\n\r\nText.\r\n')], 'undo open restores document and metadata');
    await editor.locator('#source').fill(original);
    check(await editor.locator('#undo').isDisabled(), true, 'manual changes invalidate stale fix snapshots');
  } finally {
    await editor.close();
  }
  await mkdir(new URL('../dist/',import.meta.url),{recursive:true});await page.screenshot({path:new URL('../dist/workbench-desktop.png',import.meta.url).pathname.replace(/^\/([A-Za-z]:)/,'$1'),fullPage:true});
  await writeFile(new URL('../dist/browser-results.json',import.meta.url),JSON.stringify({checks:count,passed:count,engine:'chromium'},null,2)+'\n');console.log(`Browser acceptance: ${count} checks passed.`);
}finally{await browser?.close();await new Promise(resolve=>server.close(resolve));}
