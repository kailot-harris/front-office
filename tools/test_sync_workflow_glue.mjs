#!/usr/bin/env node
// Tests the glue in .github/workflows/sync-sports.yml around tools/sync_gate.sh
// (front-office#498). tools/test_sync_gate.sh runs the gate itself; this file
// checks the parts only the workflow holds: that the gate is sourced, its
// baseline recorded and the gate called inside the loop, all before the push
// to main; that the step order is sync, deploy dispatch, report; and that the
// report step fails the run for a crashed gate or a check that could not run,
// which it does by running that step's script with stand-in env.
//
// Usage: node tools/test_sync_workflow_glue.mjs [workflow file]
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const FILE = process.argv[2] || join(__dirname, '..', '.github', 'workflows', 'sync-sports.yml');
const lines = readFileSync(FILE, 'utf8').replace(/\r\n/g, '\n').split('\n');

/** Steps of the only job, in order: [{name, run: [lines]}]. */
function steps() {
  const out = [];
  for (let i = 0; i < lines.length; i += 1) {
    const m = lines[i].match(/^(\s*)- name: (.+)$/);
    if (!m) continue;
    const ind = m[1].length;
    const step = { name: m[2].trim(), run: [] };
    let j = i + 1;
    for (; j < lines.length; j += 1) {
      const l = lines[j];
      if (l.trim() === '') continue;
      if (l.match(/^\s*/)[0].length <= ind) break;
      const r = l.match(/^(\s*)run: \|\s*$/);
      if (r) {
        const rind = r[1].length;
        for (j += 1; j < lines.length; j += 1) {
          const b = lines[j];
          if (b.trim() !== '' && b.match(/^\s*/)[0].length <= rind) break;
          step.run.push(b.slice(rind + 2));
        }
        j -= 1;
      }
    }
    out.push(step);
  }
  return out;
}

const all = steps();
const byName = (re) => {
  const s = all.find((x) => re.test(x.name));
  assert.ok(s, `no step matching ${re}`);
  return s;
};
/** Index of the one line matching re (code, not comments). */
function at(run, re, what) {
  const hits = run.map((l, i) => [l, i]).filter(([l]) => !/^\s*#/.test(l) && re.test(l));
  assert.equal(hits.length, 1, `${what}: want exactly one line matching ${re}, found ${hits.length}`);
  return hits[0][1];
}

const tests = [];
const test = (name, fn) => tests.push({ name, fn });

test('step order: sync, then Dispatch deploy, then Report held sports', () => {
  const names = all.map((s) => s.name);
  const sync = names.findIndex((n) => /^Sync requested sport subtrees$/.test(n));
  const dep = names.indexOf('Dispatch deploy');
  const rep = names.indexOf('Report held sports');
  assert.ok(sync >= 0 && dep > sync && rep > dep, `order was ${names.join(' | ')}`);
});

test('sync step: sources the gate, records the baseline, calls the gate in the loop, then pushes', () => {
  const run = byName(/^Sync requested sport subtrees$/).run;
  assert.equal(run.find((l) => l.trim() !== '').trim(), 'set -euo pipefail', 'the step must start with set -euo pipefail');
  const src = at(run, /^\s*\.\s+tools\/sync_gate\.sh\s*$/, 'sourcing');
  const rec = at(run, /node tools\/sync_sport_checks\.mjs --record-baseline "\$checks_baseline"/, 'baseline');
  const loop = at(run, /^\s*for sport in \$SPORTS; do\s*$/, 'loop');
  const call = at(run, /^\s*sync_gate_sport\s*$/, 'gate call');
  const done = run.findIndex((l, i) => i > call && /^\s*done\s*$/.test(l));
  const outs = ['held', 'hold_errors', 'crashed', 'unrun'].map((k) => at(run, new RegExp(`echo "${k}=\\$${k}" >> "\\$GITHUB_OUTPUT"`), `output ${k}`));
  const push = at(run, /^\s*git push origin "HEAD:/, 'push');
  assert.ok(src < rec && rec < loop && loop < call && call < done && done < push, 'source < baseline < loop < gate call < done < push');
  for (const o of outs) assert.ok(o > done && o < push, 'outputs are written after the loop and before the push');
});

test('report step: runs for any held sport and fails only for a crash or a check that could not run', () => {
  const rep = byName(/^Report held sports$/);
  const dir = mkdtempSync(join(tmpdir(), 'fo-glue-'));
  try {
    const script = join(dir, 'report.sh');
    writeFileSync(script, rep.run.join('\n'));
    const go = (env) => {
      const summary = join(dir, 'summary.md');
      writeFileSync(summary, '');
      const r = spawnSync('bash', ['-e', script], {
        encoding: 'utf8',
        env: { PATH: process.env.PATH, HOLD_ERRORS: '0', DISCORD_WEBHOOK: '', RUN_URL: 'https://example.invalid', GITHUB_STEP_SUMMARY: summary, ...env },
      });
      return { status: r.status, summary: readFileSync(summary, 'utf8'), out: r.stdout + r.stderr };
    };
    const plain = go({ HELD: 'nfl (checks)', CRASHED: '', UNRUN: '' });
    assert.equal(plain.status, 0, plain.out);
    assert.doesNotMatch(plain.summary, /GATE CRASHED|COULD NOT RUN/);
    const crash = go({ HELD: 'nba (checks)', CRASHED: 'nba', UNRUN: '' });
    assert.equal(crash.status, 1, crash.out);
    assert.match(crash.summary, /### GATE CRASHED for: nba/);
    const unrun = go({ HELD: 'mlb (checks), nba (checks)', CRASHED: '', UNRUN: 'mlb, nba' });
    assert.equal(unrun.status, 1, unrun.out);
    assert.match(unrun.summary, /### A CHECK COULD NOT RUN for: mlb, nba/);
    assert.doesNotMatch(unrun.summary, /GATE CRASHED/);
    const both = go({ HELD: 'a (checks), b (checks)', CRASHED: 'a', UNRUN: 'b' });
    assert.equal(both.status, 1, both.out);
    assert.match(both.summary, /GATE CRASHED for: a[\s\S]*COULD NOT RUN for: b/);
    const herr = go({ HELD: 'nfl (checks)', CRASHED: '', UNRUN: '', HOLD_ERRORS: '1' });
    assert.notEqual(herr.status, 0, herr.out);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
  const env = lines.join('\n');
  assert.match(env, /UNRUN: \$\{\{ steps\.sync\.outputs\.unrun \}\}/, 'the report step reads the unrun output');
  assert.match(env, /CRASHED: \$\{\{ steps\.sync\.outputs\.crashed \}\}/, 'the report step reads the crashed output');
});

let failed = 0;
for (const { name, fn } of tests) {
  try {
    fn();
    console.log(`ok - ${name}`);
  } catch (err) {
    failed += 1;
    console.error(`not ok - ${name}\n  ${err.message}`);
  }
}
console.log(`${tests.length - failed}/${tests.length} tests passed`);
process.exit(failed > 0 ? 1 : 0);
