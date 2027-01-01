#!/usr/bin/env node
/**
 * Tests for gate 7 (standard_scores block and the new percentile / z-score
 * fields of the ZS-1 convention, front-office#381) in
 * scripts/standard_scores_check.mjs, called by scripts/predeploy_gate.mjs.
 *
 * Fixtures in tools/fixtures/standard_scores/: valid_snake.json,
 * valid_camel.json and valid_nested.json pass (one per key style; the
 * camelCase one keeps its block inside `meta`); each bad_*.json breaks one
 * rule. Fixtures only, no network.
 *
 * Usage: node tools/test_standard_scores.mjs
 */

import assert from 'node:assert/strict';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  checkStandardScoresContent,
  checkStandardScoresFiles,
  classifyKey,
  loadSchema,
  validateAgainstSchema,
} from '../scripts/standard_scores_check.mjs';
import { checkBettingTerms, findBetTermsInJson } from '../scripts/predeploy_gate.mjs';

const __dirname = dirname(fileURLToPath(import.meta.url));
const FIX = join(__dirname, 'fixtures', 'standard_scores');
const fixturePath = (name) => join(FIX, `${name}.json`);
const load = (name) => JSON.parse(readFileSync(fixturePath(name), 'utf-8'));
const SCHEMA = loadSchema();
const SCHEMA_PATH = join(__dirname, '..', 'schemas', 'standard_scores.schema.json');

const tests = [];
const test = (name, fn) => tests.push({ name, fn });

const check = (doc) => checkStandardScoresContent(doc, { schema: SCHEMA });
const errorsOf = (name, mutate = () => {}) => { const d = load(name); mutate(d); return check(d).errors; };
/** Exactly one error, and it mentions every needle. */
function failsWith(errors, ...needles) {
  assert.equal(errors.length, 1, `expected 1 error, got ${errors.length}:\n${errors.join('\n')}`);
  for (const n of needles) assert.ok(errors[0].includes(n), `"${errors[0]}" does not mention "${n}"`);
}

/** Run gate 7 over a temp tree. `layout` = { sport: { 'rel/path.json': fixtureName | object } }. */
function runGate(layout) {
  const root = mkdtempSync(join(tmpdir(), 'fo-zs-gate-'));
  try {
    for (const [sport, files] of Object.entries(layout)) {
      for (const [rel, src] of Object.entries(files)) {
        const dest = join(root, sport, 'web', 'public', 'data', ...rel.split('/'));
        mkdirSync(dirname(dest), { recursive: true });
        if (typeof src === 'string') copyFileSync(fixturePath(src), dest);
        else writeFileSync(dest, JSON.stringify(src));
      }
    }
    return checkStandardScoresFiles(root);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}
const sportOf = (res, s) => res.sports.find((x) => x.sport === s);

// --- Passing fixtures ---------------------------------------------------------

test('schema names the 5 z_type transforms and the 4 statuses', () => {
  const stat = SCHEMA.$defs.stat.properties;
  assert.deepEqual(stat.z_type.enum, ['plain', 'log', 'sqrt', 'logit', 'normal_score']);
  assert.deepEqual(stat.status.enum, ['ranked', 'early_read', 'hidden', 'pending_335']);
});

test('valid snake_case fixture passes (legacy *_zscore and _p10 keys untouched)', () => {
  assert.deepEqual(check(load('valid_snake')), { hasBlock: true, errors: [], warnings: [] });
});

test('valid camelCase fixture passes (block nested under meta)', () => {
  assert.deepEqual(check(load('valid_camel')).errors, []);
});

test('valid nested-value fixture passes (siblings of value; stat from parent key or key field)', () => {
  assert.deepEqual(check(load('valid_nested')).errors, []);
});

test('valid fixtures pass the gate; files without the block are skipped', () => {
  const res = runGate({
    nba: { 'projections.json': 'valid_snake', 'teams/ratings.json': 'valid_nested', 'old.json': { players: [{ pts_zscore: 1.234, x_z_league: 'whatever' }] } },
    nfl: { 'clutch/players.json': 'valid_camel' },
    wnba: { 'plain.json': { season: '2026' } },
  });
  assert.equal(res.blocked, false, JSON.stringify(res.sports.map((s) => s.errors)));
  assert.equal(sportOf(res, 'nba').status, 'ok');
  assert.equal(sportOf(res, 'nba').filesWithBlock, 2);
  assert.equal(sportOf(res, 'nba').filesScanned, 3);
  assert.equal(sportOf(res, 'nfl').status, 'ok');
  assert.equal(sportOf(res, 'wnba').status, 'none');
  assert.equal(sportOf(res, 'mlb').status, 'none');
});

test('a file without a standard_scores block returns hasBlock false and no errors', () => {
  assert.deepEqual(check({ players: [{ proj_pts_percentile_league: 140, z_league: 'x' }] }), { hasBlock: false, errors: [], warnings: [] });
});

// --- Failing fixtures: one per rule -------------------------------------------

test('bad_schema: unknown z_type and status fail the schema', () => {
  const e = errorsOf('bad_schema');
  assert.equal(e.length, 2, e.join('\n'));
  assert.ok(e.some((x) => x.startsWith('schema: $.standard_scores.stats.proj_pts.z_type') && x.includes('normal_score')), e.join('\n'));
  assert.ok(e.some((x) => x.startsWith('schema: $.standard_scores.stats.proj_reb.status') && x.includes('pending_335')), e.join('\n'));
});

test('bad_percentile_range: a percentile of exactly 100 fails', () => {
  failsWith(errorsOf('bad_percentile_range'), '$.players[0].proj_pts_percentile_league', 'strictly between 0 and 100');
});

test('bad_percentile_decimals: a percentile with 2 decimals fails', () => {
  failsWith(errorsOf('bad_percentile_decimals'), 'proj_pts_percentile_league', 'more than 1 decimal');
});

test('bad_z_decimals: a z-score with 3 decimals fails', () => {
  failsWith(errorsOf('bad_z_decimals'), 'proj_pts_z_league', 'more than 2 decimals');
});

test('bad_not_ranked: fields set on a pending_335 stat fail the reliability rule', () => {
  const e = errorsOf('bad_not_ranked');
  assert.equal(e.length, 2, e.join('\n'));
  assert.ok(e.every((x) => x.includes('"pending_335"') && x.includes('null unless ranked')), e.join('\n'));
});

test('bad_small_peer_group: position group C with 8 members must publish null', () => {
  const e = errorsOf('bad_small_peer_group');
  assert.equal(e.length, 2, e.join('\n'));
  assert.ok(e.every((x) => x.includes('position group C') && x.includes('fewer than 10')), e.join('\n'));
});

test('bad_unlisted_stat: a field for a stat missing from stats fails', () => {
  failsWith(errorsOf('bad_unlisted_stat'), 'proj_ast_percentile_league', 'not listed in standard_scores.stats');
});

test('bad_key_name: pct on a listed stat fails the naming rule', () => {
  failsWith(errorsOf('bad_key_name'), 'proj_pts_pct_league', 'key name', 'spell out percentile or z');
});

// --- Rule details --------------------------------------------------------------

test('percentile: 0, negative, above 100 and strings fail; 0.5 and 99.5 pass', () => {
  for (const bad of [0, -3, 100.4, '72']) {
    assert.equal(errorsOf('valid_snake', (d) => { d.players[0].proj_pts_percentile_league = bad; }).length, 1, `value ${bad}`);
  }
  for (const ok of [0.5, 99.5, 50]) {
    assert.deepEqual(errorsOf('valid_snake', (d) => { d.players[0].proj_pts_percentile_league = ok; }), [], `value ${ok}`);
  }
});

test('z: non-numbers fail; negative and whole values pass', () => {
  failsWith(errorsOf('valid_snake', (d) => { d.players[0].proj_pts_z_league = 'Infinity'; }), 'finite number');
  failsWith(errorsOf('valid_camel', (d) => { d.players[0].clutchTsPctZPosition = { v: 1 }; }), 'finite number');
  assert.deepEqual(errorsOf('valid_snake', (d) => { d.players[0].proj_pts_z_league = -3; }), []);
});

test('reliability rule: early_read and hidden stats publish null; null always passes', () => {
  for (const status of ['early_read', 'hidden']) {
    failsWith(errorsOf('valid_snake', (d) => { d.standard_scores.stats.proj_pts.status = status; d.players.pop(); for (const k of ['proj_pts_percentile_league', 'proj_pts_percentile_position', 'proj_pts_z_position']) d.players[0][k] = null; }), `"${status}"`);
  }
  failsWith(errorsOf('valid_nested', (d) => { d.teams[0].share.z_league = 0.4; }), '$.teams[0].share.z_league', '"early_read"');
});

/** The valid snake_case fixture with its stat renamed: block key and row keys. */
const renamedStat = (key, status) => {
  const d = JSON.parse(JSON.stringify(load('valid_snake')).replaceAll('proj_pts', key));
  d.standard_scores.stats[key].status = status;
  delete d.standard_scores.stats[key].basis;
  return d;
};

test('early-read scores: wpa_total early reads may carry scores; no other stat or status may', () => {
  assert.deepEqual(check(renamedStat('wpa_total', 'early_read')).errors, []);
  for (const [key, status] of [['wpa_total', 'hidden'], ['wpa_total', 'pending_335'], ['wpa_neutral_total', 'early_read'], ['off_wpa_total', 'early_read']]) {
    const errs = check(renamedStat(key, status)).errors;
    assert.ok(errs.some((e) => e.includes(`"${status}"`)), `${key} ${status}: ${errs.join(' | ')}`);
  }
});

test('early-read scores: wpa_total still publishes null in a peer group under 10', () => {
  const d = renamedStat('wpa_total', 'early_read');
  d.standard_scores.stats.wpa_total.peer_groups.league = 9;
  const errs = check(d).errors;
  assert.ok(errs.length >= 1 && errs.every((e) => e.includes('fewer than 10')), errs.join(' | '));
});

test('basis: observed and projection pass; any other value fails the schema', () => {
  for (const basis of ['observed', 'projection']) {
    assert.deepEqual(errorsOf('valid_snake', (d) => { d.standard_scores.stats.proj_pts.basis = basis; }), []);
  }
  assert.deepEqual(errorsOf('valid_snake', (d) => {
    const s = d.standard_scores.stats.proj_pts; s.basis = 'projection'; s.sample_minimum = null; s.split_half_agreement = null;
  }), [], 'a ranked projection needs no split-half value');
  const errs = errorsOf('valid_snake', (d) => { d.standard_scores.stats.proj_pts.basis = 'forecast'; });
  assert.ok(errs.length >= 1 && errs.some((e) => e.includes('basis')), errs.join(' | '));
});

test('leader-card rows: the stat comes from the enclosing card key', () => {
  const doc = {
    standard_scores: { convention_version: 1, season: '2026-27', outlier_abs_z: 2.0, stats: {
      pts: { z_type: 'sqrt', lower_is_better: false, peer_groups: { league: 300, position: { G: 120, F: 110, C: 70 } }, sample_unit: 'games', sample_minimum: 2, split_half_agreement: 0.75, status: 'ranked' },
    } },
    cards: [{ key: 'pts', leaders: { all: [{ player_id: 'a', position_group: 'G', value: 30.1, percentile_league: 99.5, z_league: 2.4, percentile_position: 99.1, z_position: 2.2 }] } }],
  };
  assert.deepEqual(check(doc).errors, []);
  doc.cards[0].key = 'not_listed';
  assert.ok(check(doc).errors.length >= 1, 'a card key missing from stats must fail');
});

test('sidecar: <name>.standard_scores.json checks the array file beside it', () => {
  const block = { convention_version: 1, season: '2026-27', outlier_abs_z: 2.0, stats: {
    proj_pts: { z_type: 'sqrt', lower_is_better: false, peer_groups: { league: 300, position: { G: 120, F: 110, C: 70 } }, sample_unit: 'projected games', sample_minimum: null, split_half_agreement: null, status: 'ranked', basis: 'projection' },
  } };
  const rows = [{ player_id: 'a', position: 'G', proj_pts: 31.5, pts_zscore: 3.1, proj_pts_percentile_league: 99.7, proj_pts_z_league: 3.02, proj_pts_percentile_position: 99.2, proj_pts_z_position: 2.81 }];
  const ok = runGate({ nba: { 'proj.json': rows, 'proj.standard_scores.json': { standard_scores: block } } });
  assert.equal(sportOf(ok, 'nba').status, 'ok', JSON.stringify(sportOf(ok, 'nba').errors));
  assert.equal(sportOf(ok, 'nba').filesWithBlock, 1);
  const bad = runGate({ nba: { 'proj.json': [{ ...rows[0], proj_pts_z_league: 3.021 }], 'proj.standard_scores.json': { standard_scores: block } } });
  assert.equal(sportOf(bad, 'nba').status, 'failed');
  assert.ok(sportOf(bad, 'nba').errors.some((e) => e.includes('proj_pts_z_league')));
  const orphan = runGate({ nba: { 'proj.standard_scores.json': { standard_scores: block } } });
  assert.ok(sportOf(orphan, 'nba').errors.some((e) => e.includes('missing')));
});

test('peer groups: small league group, missing position group, all-small groups', () => {
  failsWith(errorsOf('valid_nested', (d) => { d.standard_scores.stats.ortg.peer_groups.league = 9; d.teams.pop(); d.teams[0].ratings.ortg.z_league = null; }), 'percentile_league', 'league peer group of "ortg" has 9');
  failsWith(errorsOf('valid_nested', (d) => { d.teams[0].ratings.ortg.z_position = 1.1; }), 'no position peer group');
  // Row with no position field: checked only when every group is small.
  const noPos = (d) => { delete d.players[0].position; d.players.pop(); };
  assert.deepEqual(errorsOf('valid_snake', noPos), []);
  const e = errorsOf('valid_snake', (d) => { noPos(d); d.standard_scores.stats.proj_pts.peer_groups.position = { G: 4, C: 3 }; });
  assert.equal(e.length, 2, e.join('\n'));
  assert.ok(e.every((x) => x.includes('every position group')));
});

test('key names: valid forms, legacy keys and misspellings', () => {
  const declared = (n) => n === 'projpts';
  assert.deepEqual(classifyKey('proj_pts_percentile_position'), { kind: 'field', score: 'percentile', peer: 'position', base: 'proj_pts' });
  assert.deepEqual(classifyKey('clutchTsPctZLeague'), { kind: 'field', score: 'z', peer: 'league', base: 'clutchTsPct' });
  assert.deepEqual(classifyKey('z_league', { hasValueSibling: true }), { kind: 'nested', score: 'z', peer: 'league' });
  for (const legacy of ['pts_zscore', 'praZscore', 'primary_zscore', 'form_z', 'z', 'z_full_window', 'z_max', 'release_z', 'pts_p10', 'fg_pct', 'percentile', 'radarPercentiles', 'min_teams_for_z']) {
    assert.equal(classifyKey(legacy, { isDeclared: declared }), null, legacy);
  }
  const bad = {
    z_league: /beside a "value" key/,
    projPts_z_league: /mixes case styles/,
    proj_ptsZLeague: /mixes case styles/,
    proj_pts_z_team: /peer suffix "team"/,
    proj_pts_percentile_conference: /peer suffix "conference"/,
    proj_pts_zscore_league: /spells the score as "zscore"/,
    projPtsPctlPosition: /spells the score as "pctl"/,
    proj_pts_p50_league: /uses "p50"/,
    proj_pts_league_percentile: /peer before the score/,
  };
  for (const [key, re] of Object.entries(bad)) {
    const c = classifyKey(key, { isDeclared: declared });
    assert.equal(c && c.kind, 'bad', key);
    assert.match(c.message, re, key);
  }
  // pct / _p<n> on a stat that is not listed are left alone (existing keys).
  assert.equal(classifyKey('fg_pct_league', { isDeclared: declared }), null);
});

test('key names inside a file: misnamed and misplaced keys fail with their path', () => {
  failsWith(errorsOf('valid_snake', (d) => { d.players[0].z_position = null; }), '$.players[0].z_position', 'beside a "value" key');
  failsWith(errorsOf('valid_camel', (d) => { d.players[1].clutchTsPct_z_league = null; }), 'mixes case styles');
  failsWith(errorsOf('valid_nested', (d) => { d.teams[1].ratings.drtg = { value: 111, z_league: null }; }), 'none of "drtg", "ratings.drtg"');
});

test('one block per file; the block is not scanned as fields', () => {
  failsWith(errorsOf('valid_snake', (d) => { d.extra = { standard_scores: d.standard_scores }; }), '2 standard_scores blocks');
  // A stats entry name that looks like a field does not trip the key checks.
  assert.deepEqual(errorsOf('valid_snake', (d) => { d.standard_scores.stats.proj_pts.peer_groups.position.C = 52; d.players[1].proj_pts_percentile_position = 20.0; d.players[1].proj_pts_z_position = -0.8; }), []);
});

test('bad fixtures each block the gate; invalid JSON naming the block fails too', () => {
  for (const name of ['bad_schema', 'bad_percentile_range', 'bad_percentile_decimals', 'bad_z_decimals', 'bad_not_ranked', 'bad_small_peer_group', 'bad_unlisted_stat', 'bad_key_name']) {
    const res = runGate({ mlb: { 'deep/dir/file.json': name } });
    assert.equal(res.blocked, true, name);
    assert.equal(sportOf(res, 'mlb').status, 'failed', name);
    assert.ok(sportOf(res, 'mlb').errors.every((e) => e.startsWith('mlb/web/public/data/deep/dir/file.json: ')), name);
  }
  const root = mkdtempSync(join(tmpdir(), 'fo-zs-gate-'));
  try {
    const dir = join(root, 'nba', 'web', 'public', 'data');
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, 'broken.json'), '{"standard_scores": {');
    const res = checkStandardScoresFiles(root);
    assert.equal(res.blocked, true);
    assert.ok(sportOf(res, 'nba').errors[0].includes('not valid JSON'));
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('validator refuses schema keywords it does not implement', () => {
  assert.throws(() => validateAgainstSchema(1, { oneOf: [] }), /unsupported schema keyword "oneOf"/);
  assert.throws(() => validateAgainstSchema(1, { $ref: '#/$defs/nope' }), /unresolvable/);
  assert.deepEqual(validateAgainstSchema(load('valid_snake').standard_scores, SCHEMA), []);
});

test('schema and fixtures pass betting-term gate 4', () => {
  assert.deepEqual(findBetTermsInJson(JSON.parse(readFileSync(SCHEMA_PATH, 'utf-8'))), []);
  for (const name of ['valid_snake', 'valid_camel', 'valid_nested']) assert.deepEqual(findBetTermsInJson(load(name)), [], name);
  const root = mkdtempSync(join(tmpdir(), 'fo-zs-gate4-'));
  try {
    mkdirSync(join(root, 'schemas'));
    copyFileSync(SCHEMA_PATH, join(root, 'schemas', 'standard_scores.schema.json'));
    assert.deepEqual(checkBettingTerms(root).hits, []);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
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
