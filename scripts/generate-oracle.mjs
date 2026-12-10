import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';
import { applyFixes, getVersion } from 'markdownlint';
import { lint } from 'markdownlint/sync';

// This is a development oracle, never a runtime dependency of MoonMarkLint.
const root = fileURLToPath(new URL('../', import.meta.url));
const fixtures = path.join(root, 'tests/fixtures/markdownlint');
const tests = path.join(fixtures, 'test');
const output = path.join(fixtures, 'oracle.json');
const manifestFile = path.join(fixtures, 'source-manifest.json');
const check = process.argv.includes('--check');
assert.equal(getVersion(), '0.42.2', 'The oracle must use the pinned reference version');
const provenance = JSON.parse(await fs.readFile(path.join(fixtures, 'provenance.json'), 'utf8'));
assert.equal(provenance.commit, '92992da11c2da77f8c4261378563098f3dc77f80');
const digest = (input) => createHash('sha256').update(input).digest('hex');
const slash = (input) => input.replaceAll(path.sep, '/');
const filenames = [];
async function inventory(directory) {
  for (const entry of (await fs.readdir(directory, { withFileTypes: true })).sort((a, b) => a.name.localeCompare(b.name, 'en'))) {
    const target = path.join(directory, entry.name);
    if (entry.isDirectory()) await inventory(target);
    else filenames.push(target);
  }
}
await inventory(tests);
const manifest = Object.fromEntries(await Promise.all(filenames.map(async (filename) => [
  slash(path.relative(fixtures, filename)), digest(await fs.readFile(filename)),
])));
try {
  assert.deepEqual(manifest, JSON.parse(await fs.readFile(manifestFile, 'utf8')), 'Fixed upstream inputs were changed');
} catch (error) {
  if (error.code !== 'ENOENT' || check) throw error;
  await fs.writeFile(manifestFile, `${JSON.stringify(manifest, null, 2)}\n`);
}

const cases = [];
const optionCoverage = {};
const invalidInlineJson = new Set();
let currentConfigTest = '';
const referenceRules = (await import(new URL('../node_modules/markdownlint/lib/rules.mjs', import.meta.url))).default;
const ids = referenceRules.map((rule) => rule.names[0]).sort();
assert.equal(ids.length, 53);
const aliases = new Map();
for (const rule of referenceRules) {
  for (const name of [...rule.names, ...rule.tags]) {
    const key = name.toLowerCase();
    aliases.set(key, [...(aliases.get(key) || []), rule.names[0]]);
  }
}
function collectOptions(config) {
  for (const [name, value] of Object.entries(config || {})) {
    for (const rule of aliases.get(name.toLowerCase()) || []) {
      const bucket = (optionCoverage[rule] ||= new Set());
      bucket.add(JSON.stringify(value));
    }
  }
}
function inlineOptions(source, filename) {
  for (const match of source.matchAll(/<!--\s*markdownlint-configure-file\s+([\s\S]*?)-->/gi)) {
    try { collectOptions(JSON.parse(match[1])); }
    catch { invalidInlineJson.add(filename); }
  }
}
function finding(error) {
  const fix = error.fixInfo;
  return {
    rule: error.ruleNames[0],
    line: error.lineNumber,
    column: error.errorRange?.[0] ?? 1,
    length: error.errorRange?.[1] ?? 0,
    detail: error.errorDetail ?? null,
    context: error.errorContext ?? null,
    fix: fix ? {
      line: fix.lineNumber ?? error.lineNumber,
      column: fix.editColumn ?? 1,
      delete_count: fix.deleteCount ?? 0,
      insert_text: fix.insertText ?? '',
    } : null,
  };
}
function record(id, source, config, options, origin, sourcePath) {
  const request = {
    strings: { input: source }, config,
    ...(options.noInlineConfig ? { noInlineConfig: true } : {}),
  };
  const errors = lint(request).input;
  const fixed = applyFixes(source, errors);
  collectOptions(config);
  inlineOptions(source, sourcePath);
  cases.push({
    id, origin, source_path: sourcePath, source_sha256: digest(source), source,
    config, options: { noInlineConfig: !!options.noInlineConfig },
    expected: errors.map(finding), reference_errors: errors, fixed,
  });
  return errors;
}

// This is precisely the population enumerated by upstream's scenarios suite,
// including inline configuration/directives, GFM, Unicode and fix snapshots.
const markdownFiles = filenames.filter((filename) => path.dirname(filename) === tests && filename.endsWith('.md')).sort();
assert.equal(markdownFiles.length, 437, 'The pinned upstream scenario corpus must remain complete');
for (const filename of markdownFiles) {
  const source = await fs.readFile(filename, 'utf8');
  const relative = `test/${path.basename(filename)}`;
  record(`scenario/${path.basename(filename)}`, source, {}, {}, {
    entry: 'test/markdownlint-test-scenarios.mjs', suite: 'all top-level .md files',
  }, relative);
}

// Execute upstream's actual configuration declarations and registered test
// callbacks, rather than manually recreating their expected configurations.
// The selected section contains only pure config/alias/default/severity cases;
// unrelated filesystem/custom-parser/API-format tests remain in the fixture
// sources and are explicitly outside this native engine's oracle contract.
const main = await fs.readFile(path.join(tests, 'markdownlint-test.mjs'), 'utf8');
const start = main.indexOf('  function normalizeLintResults(');
const end = main.indexOf('  test("styleFiles",');
assert(start >= 0 && end > start, 'Pinned upstream configuration section was not found');
const registrations = [];
const configSource = main.slice(start, end);
const context = vm.createContext({
  test(name, callback) { registrations.push({ name, callback }); },
  async lintPromise(options) {
    const config = JSON.parse(JSON.stringify(options.config || {}));
    const result = {};
    for (const file of options.files) {
      const relative = file.replace(/^\.\//, '');
      assert(relative.startsWith('test/') && !relative.includes('..'), 'Unexpected upstream fixture path');
      const source = await fs.readFile(path.join(fixtures, relative), 'utf8');
      result[file] = record(`config/${currentConfigTest}/${path.basename(file)}`, source, config, options, {
        entry: 'test/markdownlint-test.mjs', test: currentConfigTest,
      }, relative);
    }
    return result;
  },
});
new vm.Script(configSource, { filename: 'upstream/markdownlint-test.mjs#configuration-section' }).runInContext(context, { timeout: 1000 });
assert(registrations.length >= 30, 'Configuration declarations were not captured');
for (const { name, callback } of registrations) {
  currentConfigTest = name;
  await callback({ plan() {}, assert: { deepEqual(actual, expected) {
    // The vm owns a separate Array prototype; compare the declared JSON data.
    assert.deepEqual(JSON.parse(JSON.stringify(actual)), JSON.parse(JSON.stringify(expected)));
  } } });
}

const covered = new Set(cases.flatMap((entry) => entry.expected.map((entry) => entry.rule)));
const missing = ids.filter((id) => !covered.has(id));
assert.deepEqual(missing, [], 'Every shipped rule must have a positive upstream regression');
const data = {
  reference: { name: 'markdownlint', version: getVersion(), commit: provenance.commit, license: 'MIT' },
  scope: {
    scenarios: markdownFiles.length, configuration_tests: registrations.length,
    configuration_source_sha256: digest(configSource),
    excluded_api_suites: ['filesystem/config-file loading', 'custom rule/plugin callbacks', 'alternate parser factories', 'result object API formats'],
    comparison: 'Exact native diagnostics and one-pass fix output; reference_errors retain original upstream diagnostics',
    inline_json_parse_failures: [...invalidInlineJson].sort(),
  },
  coverage: Object.fromEntries(ids.map((id) => [id, {
    cases: cases.filter((entry) => entry.expected.some((finding) => finding.rule === id)).length,
    findings: cases.reduce((sum, entry) => sum + entry.expected.filter((finding) => finding.rule === id).length, 0),
    configurations: [...(optionCoverage[id] || [])].sort().map((entry) => JSON.parse(entry)),
  }])),
  cases,
};
const serialized = `${JSON.stringify(data, null, 2)}\n`;
if (check) assert.equal(await fs.readFile(output, 'utf8'), serialized, 'Oracle is stale; regenerate and review it');
else await fs.writeFile(output, serialized);
console.log(JSON.stringify({ scenarios: markdownFiles.length, configurationTests: registrations.length, cases: cases.length, rules: covered.size, findings: cases.reduce((sum, entry) => sum + entry.expected.length, 0), bytes: Buffer.byteLength(serialized), check }));
