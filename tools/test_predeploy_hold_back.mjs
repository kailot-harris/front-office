#!/usr/bin/env node
/**
 * Tests for the gate 5/6 hold-back decision (front-office#357, owner decision
 * 2026-12-10) in scripts/predeploy_gate.mjs: a sport that fails the forecast
 * ledger or the Win Probability Added check is held back and the other
 * sports deploy. Hold-back is on only when deploy.yml sets
 * PREDEPLOY_HOLD_BACK=1; every sport failing still blocks.
 *
 * Usage: node tools/test_predeploy_hold_back.mjs
 */

import assert from 'node:assert/strict';

import { gate56Decision, guardSummaryLines, heldBackSports } from '../scripts/predeploy_gate.mjs';

const r = (sport, status) => ({ sport, status });
const ok4 = ['mlb', 'nba', 'nfl', 'wnba'].map((s) => r(s, 'ok'));

const tests = [];
const test = (name, fn) => tests.push({ name, fn });

test('no failures: nothing held back, not blocked', () => {
  const held = heldBackSports(ok4, ok4);
  assert.deepEqual(held, []);
  assert.deepEqual(gate56Decision(held, { holdBack: true }), { blocked: false, heldBack: [] });
  assert.deepEqual(gate56Decision(held, { holdBack: false }), { blocked: false, heldBack: [] });
});

test('missing files are not failures', () => {
  assert.deepEqual(heldBackSports([r('mlb', 'missing')], [r('wnba', 'missing')]), []);
});

test('one sport failing either gate is held back when hold-back is on', () => {
  const held = heldBackSports([r('nba', 'failed'), r('nfl', 'ok')], [r('mlb', 'ok')]);
  assert.deepEqual(held, ['nba']);
  assert.deepEqual(gate56Decision(held, { holdBack: true }), { blocked: false, heldBack: ['nba'] });
});

test('a sport failing both gates is listed once; lists are sorted', () => {
  const held = heldBackSports([r('wnba', 'failed'), r('mlb', 'failed')], [r('wnba', 'failed')]);
  assert.deepEqual(held, ['mlb', 'wnba']);
});

test('hold-back off (pull-request check, local runs): any failure blocks', () => {
  assert.deepEqual(gate56Decision(['nba'], { holdBack: false }), { blocked: true, heldBack: [] });
});

test('every sport failing blocks even with hold-back on', () => {
  const all = ['mlb', 'nba', 'nfl', 'wnba'];
  assert.deepEqual(gate56Decision(all, { holdBack: true }), { blocked: true, heldBack: [] });
});

test('three of four failing still deploys the fourth', () => {
  assert.deepEqual(gate56Decision(['mlb', 'nba', 'nfl'], { holdBack: true }), { blocked: false, heldBack: ['mlb', 'nba', 'nfl'] });
});

test('gate 3 summary drops the guard\'s [SCAN], [EXCLUDED] and [SKIPPED] listings, keeps violations', () => {
  const out = [
    '  [SCAN] nba/build_a.R (reasons: build_or_export_floor)',
    '  [EXCLUDED] nba/tests/build_t.R (reasons: build_or_export_floor; justification: x)',
    '  [SKIPPED] nba/helper.R (reason: no class matched)',
    'check_fabrication_idioms: FAILED -- 1 unreviewed fabrication idiom(s) detected across 1 file(s), skipped 1 (1 no class matched, 1 excluded):',
    '  - nba/build_a.R:1 [unreviewed_rng] runif(1)',
  ].join('\n');
  assert.deepEqual(guardSummaryLines(out), [
    'check_fabrication_idioms: FAILED -- 1 unreviewed fabrication idiom(s) detected across 1 file(s), skipped 1 (1 no class matched, 1 excluded):',
    '  - nba/build_a.R:1 [unreviewed_rng] runif(1)',
  ]);
});

let failed = 0;
for (const { name, fn } of tests) {
  try {
    await fn();
    console.log(`PASS ${name}`);
  } catch (err) {
    failed++;
    console.log(`FAIL ${name}\n  ${err.message}`);
  }
}
console.log(`\n${tests.length - failed}/${tests.length} passed`);
process.exitCode = failed ? 1 : 0;
