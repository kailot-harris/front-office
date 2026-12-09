#!/usr/bin/env node
/**
 * Tests for gate 5 (forecast ledger, front-office#298) in
 * scripts/forecast_ledger_check.mjs, called by scripts/predeploy_gate.mjs.
 *
 * Fixtures in tools/fixtures/forecast_ledger/: previous.json stands for the
 * deployed ledger; valid.json is the next refresh (one result filled in, one
 * new row); late_forecast.json, edited_past_row.json and removed_row.json
 * each break one rule against it.
 *
 * Fixtures only, no network: the deployed ledger comes from a stub loader or
 * a stub fetch.
 *
 * Usage: node tools/test_forecast_ledger.mjs
 */

import assert from 'node:assert/strict';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  archiveRelPath,
  checkForecastLedgers,
  checkLedgerContent,
  compareWithPrevious,
  loadLedgerSchema,
  makePreviousLoader,
  seasonRollover,
  validateAgainstSchema,
} from '../scripts/forecast_ledger_check.mjs';
import { checkBettingTerms, findBetTermsInText, scanJsonFileForBetTerms } from '../scripts/predeploy_gate.mjs';

const __dirname = dirname(fileURLToPath(import.meta.url));
const FIX = join(__dirname, 'fixtures', 'forecast_ledger');
const fixturePath = (name) => join(FIX, `${name}.json`);
const load = (name) => JSON.parse(readFileSync(fixturePath(name), 'utf-8'));
const SCHEMA = loadLedgerSchema();

const tests = [];
const test = (name, fn) => tests.push({ name, fn });

// Run the full gate over a temp tree with `ledgers` = { sport: fixtureName }.
async function runGate(ledgers, previous = {}) {
  const root = mkdtempSync(join(tmpdir(), 'fo-ledger-gate-'));
  try {
    for (const [sport, name] of Object.entries(ledgers)) {
      const dest = join(root, sport, 'web', 'public', 'data', 'forecast_ledger.json');
      mkdirSync(dirname(dest), { recursive: true });
      copyFileSync(fixturePath(name), dest);
    }
    const loadPrevious = async (sport) =>
      previous[sport] ? { status: 'found', ledger: load(previous[sport]) } : { status: 'none' };
    return await checkForecastLedgers(root, { loadPrevious });
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}
const nba = (res) => res.sports.find((s) => s.sport === 'nba');

// --- Success criteria cases ---------------------------------------------

test('valid ledger validates against the schema', () => {
  assert.deepEqual(validateAgainstSchema(load('valid'), SCHEMA), []);
  assert.deepEqual(validateAgainstSchema(load('previous'), SCHEMA), []);
});

test('valid ledger passes the gate against the deployed ledger', async () => {
  const res = await runGate({ nba: 'valid' }, { nba: 'previous' });
  assert.equal(nba(res).status, 'ok', nba(res).errors.join('\n'));
  assert.equal(res.blocked, false);
});

test('late-forecast ledger fails (genuine row forecast after game_start)', async () => {
  const res = await runGate({ nba: 'late_forecast' }, { nba: 'previous' });
  assert.equal(res.blocked, true);
  assert.ok(nba(res).errors.some((e) => e.includes('late forecast') && e.includes('fixture-0003')), nba(res).errors.join('\n'));
});

test('edited-past-row ledger fails (home_win_probability rewritten)', async () => {
  const res = await runGate({ nba: 'edited_past_row' }, { nba: 'previous' });
  assert.equal(res.blocked, true);
  assert.ok(nba(res).errors.some((e) => e.startsWith('edited row: (fixture-0001, genuine)') && e.includes('home_win_probability')), nba(res).errors.join('\n'));
});

test('removed-row ledger fails (deployed row gone)', async () => {
  const res = await runGate({ nba: 'removed_row' }, { nba: 'previous' });
  assert.equal(res.blocked, true);
  assert.ok(nba(res).errors.some((e) => e.startsWith('removed row: (fixture-0001, backtest)')), nba(res).errors.join('\n'));
});

test('sport with no ledger warns, does not block (exit 0)', async () => {
  const res = await runGate({ nba: 'valid' }, { nba: 'previous' });
  for (const sport of ['mlb', 'nfl', 'wnba']) {
    const s = res.sports.find((r) => r.sport === sport);
    assert.equal(s.status, 'missing');
    assert.deepEqual(s.errors, []);
    assert.ok(s.warnings[0].startsWith('no ledger yet'));
  }
  assert.equal(res.blocked, false);
  const none = await runGate({});
  assert.equal(none.blocked, false);
  assert.ok(none.sports.every((s) => s.status === 'missing'));
});

test('ledger removed after it was deployed fails', async () => {
  const res = await runGate({}, { nba: 'previous' });
  assert.equal(res.blocked, true);
  assert.ok(nba(res).errors[0].startsWith('removed ledger'));
});

test('first publish (no deployed ledger) passes on content checks alone', async () => {
  const res = await runGate({ nba: 'valid' });
  assert.equal(nba(res).status, 'ok');
});

// --- Deployed-ledger loader --------------------------------------------

const stubFetch = (status, body = '') => async () => ({ status, ok: status >= 200 && status < 300, text: async () => body });

test('deployed ledger 404 means "no previous ledger"', async () => {
  const r = await makePreviousLoader('https://example.invalid/front-office', stubFetch(404))('nba');
  assert.deepEqual(r, { status: 'none' });
});

test('deployed ledger 200 is parsed', async () => {
  const body = readFileSync(fixturePath('previous'), 'utf-8');
  const r = await makePreviousLoader('https://example.invalid/front-office', stubFetch(200, body))('nba');
  assert.equal(r.status, 'found');
  assert.equal(r.ledger.rows.length, 3);
});

test('deployed ledger 5xx or network error is "unknown" and warns, not blocks', async () => {
  assert.equal((await makePreviousLoader('https://example.invalid', stubFetch(503))('nba')).status, 'unknown');
  const thrower = async () => { throw new Error('getaddrinfo ENOTFOUND'); };
  assert.equal((await makePreviousLoader('https://example.invalid', thrower)('nba')).status, 'unknown');
  const root = mkdtempSync(join(tmpdir(), 'fo-ledger-gate-'));
  try {
    const dest = join(root, 'nba', 'web', 'public', 'data', 'forecast_ledger.json');
    mkdirSync(dirname(dest), { recursive: true });
    copyFileSync(fixturePath('valid'), dest);
    const res = await checkForecastLedgers(root, { loadPrevious: makePreviousLoader('https://example.invalid', stubFetch(503)) });
    assert.equal(nba(res).status, 'ok');
    assert.ok(nba(res).warnings.some((w) => w.startsWith('append-only check skipped')));
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('previous base "none" skips the append-only check', async () => {
  assert.equal((await makePreviousLoader('none')('nba')).status, 'unknown');
});

// --- Append-only rules ---------------------------------------------------

test('home_won may go null -> result, but never result -> other result', () => {
  const prev = load('previous');
  assert.deepEqual(compareWithPrevious(prev, load('valid')).errors, []);
  const flipped = load('valid');
  flipped.rows[0].home_won = false; // was true when deployed
  assert.ok(compareWithPrevious(prev, flipped).errors[0].includes('home_won: true -> false'));
  const cleared = load('valid');
  cleared.rows[0].home_won = null;
  assert.equal(compareWithPrevious(prev, cleared).errors.length, 1);
});

test('forecast_generated_at may not be rewritten (rerun keeps first forecast)', () => {
  const cur = load('valid');
  cur.rows[1].forecast_generated_at = '2026-12-08T20:00:00Z';
  assert.ok(compareWithPrevious(load('previous'), cur).errors[0].includes('forecast_generated_at'));
});

test('postponed game: later game_start is allowed with a warning', () => {
  const prev = load('previous');
  const cur = load('valid');
  cur.rows[1].home_won = null;
  cur.rows[1].game_start = '2026-12-10T00:30:00Z';
  cur.rows[1].game_date = '2026-12-09';
  const res = compareWithPrevious(prev, cur);
  assert.deepEqual(res.errors, []);
  assert.ok(res.warnings[0].startsWith('postponed: (fixture-0002, genuine)'));
});

test('game_start may not move to before the forecast, nor on a final game', () => {
  const prev = load('previous');
  const early = load('valid');
  early.rows[1].home_won = null;
  early.rows[1].game_start = '2026-12-08T12:00:00Z';
  assert.ok(compareWithPrevious(prev, early).errors[0].includes('not after forecast_generated_at'));
  const finalMoved = load('valid');
  finalMoved.rows[0].game_start = '2026-12-07T01:00:00Z';
  assert.ok(compareWithPrevious(prev, finalMoved).errors[0].includes('final game'));
});

// --- Content rules -------------------------------------------------------

test('schema rejects bad shapes', () => {
  const bad = (mutate) => { const l = load('valid'); mutate(l); return checkLedgerContent(l, { sport: 'nba', schema: SCHEMA }).errors; };
  assert.ok(bad((l) => { l.rows[0].kind = 'live'; })[0].includes('kind'));
  assert.ok(bad((l) => { l.rows[0].home_win_probability = 1; })[0].includes('home_win_probability'));
  assert.ok(bad((l) => { l.rows[0].home_win_probability = 0; })[0].includes('home_win_probability'));
  assert.ok(bad((l) => { l.rows[0].baseline_coin_flip = 0.4; })[0].includes('baseline_coin_flip'));
  assert.ok(bad((l) => { l.rows[0].home_won = 'yes'; })[0].includes('home_won'));
  assert.ok(bad((l) => { l.rows[0].extra_field = 1; })[0].includes('unexpected key'));
  assert.ok(bad((l) => { delete l.rows[0].baseline_home_record; })[0].includes('baseline_home_record'));
  assert.ok(bad((l) => { l.rows[0].game_start = '2026-12-07T00:30:00-05:00'; })[0].includes('game_start'));
  assert.ok(bad((l) => { l.schema_version = 2; })[0].includes('schema_version'));
  assert.ok(bad((l) => { l.sport = 'nhl'; })[0].includes('sport'));
});

test('sport must match its folder; teams must differ; one row per game per kind', () => {
  const l = load('valid');
  assert.ok(checkLedgerContent(l, { sport: 'wnba', schema: SCHEMA }).errors[0].includes('published under wnba/'));
  const same = load('valid');
  same.rows[0].away_team = same.rows[0].home_team;
  assert.ok(checkLedgerContent(same, { sport: 'nba', schema: SCHEMA }).errors.some((e) => e.includes('home_team and away_team')));
  const dup = load('valid');
  dup.rows.push({ ...dup.rows[3], home_win_probability: 0.7 });
  assert.ok(checkLedgerContent(dup, { sport: 'nba', schema: SCHEMA }).errors.some((e) => e.includes('duplicate')));
});

test('backtest rows may be written after game_start; results need a started game', () => {
  const l = load('valid');
  assert.deepEqual(checkLedgerContent(l, { sport: 'nba', schema: SCHEMA }).errors, []); // rows[2] is a late backtest
  l.rows[3].home_won = true; // game starts after the file was written
  assert.ok(checkLedgerContent(l, { sport: 'nba', schema: SCHEMA }).errors[0].includes('home_won is set'));
});

test('forecast newer than the file generated_at is rejected', () => {
  const l = load('valid');
  l.generated_at = '2026-12-09T10:00:00Z';
  assert.ok(checkLedgerContent(l, { sport: 'nba', schema: SCHEMA }).errors.some((e) => e.includes("after the file's generated_at")));
});

test('validator refuses schema keywords it does not implement', () => {
  assert.throws(() => validateAgainstSchema(1, { oneOf: [] }), /unsupported schema keyword "oneOf"/);
});

// --- Gate 4 (betting terms) over the ledger -----------------------------

test('ledger key names and schema property names pass betting-term gate 4', () => {
  const keys = new Set(Object.keys(SCHEMA.properties));
  for (const k of Object.keys(SCHEMA.properties.rows.items.properties)) keys.add(k);
  for (const k of keys) assert.deepEqual(findBetTermsInText(k), [], `banned term in key ${k}`);
  for (const name of ['valid', 'previous', 'late_forecast', 'edited_past_row', 'removed_row']) {
    assert.deepEqual(scanJsonFileForBetTerms(fixturePath(name)), [], name);
  }
});

test('gate 4 run over a sport tree with a published ledger is clean', () => {
  const root = mkdtempSync(join(tmpdir(), 'fo-ledger-bet-'));
  try {
    for (const sport of ['mlb', 'nba', 'nfl', 'wnba']) {
      const dest = join(root, sport, 'web', 'public', 'data', 'forecast_ledger.json');
      mkdirSync(dirname(dest), { recursive: true });
      copyFileSync(fixturePath('valid'), dest);
    }
    const res = checkBettingTerms(root);
    assert.equal(res.filesScanned, 4);
    assert.deepEqual(res.hits, []);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

// --- Season rollover (owner decision 2026-12-09) ---------------------------

// Gate over a temp tree: nba ledger = `current`, optional archive for the
// deployed season, deployed ledger = previous.json (season 2026-27).
async function runRollover(current, archive) {
  const root = mkdtempSync(join(tmpdir(), 'fo-ledger-roll-'));
  try {
    const dest = join(root, 'nba', 'web', 'public', 'data', 'forecast_ledger.json');
    mkdirSync(dirname(dest), { recursive: true });
    writeFileSync(dest, JSON.stringify(current));
    if (archive) {
      const a = join(root, 'nba', archiveRelPath('2026-27'));
      mkdirSync(dirname(a), { recursive: true });
      writeFileSync(a, JSON.stringify(archive));
    }
    const loadPrevious = async (sport) => (sport === 'nba' ? { status: 'found', ledger: load('previous') } : { status: 'none' });
    return nba(await checkForecastLedgers(root, { loadPrevious }));
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}
const newSeason = () => ({ ...load('valid'), season: '2027-28', generated_at: '2027-10-20T14:00:00Z', rows: [] });

test('season rollover with a complete archive passes', async () => {
  const r = await runRollover(newSeason(), load('valid'));
  assert.equal(r.status, 'ok', r.errors.join('\n'));
  assert.ok(r.warnings.some((w) => w.includes('season rollover')));
});

test('season rollover without an archive fails', async () => {
  const r = await runRollover(newSeason(), null);
  assert.equal(r.status, 'failed');
  assert.match(r.errors.join('\n'), /archive .* is missing/);
});

test('season rollover with an archive missing a deployed row fails', async () => {
  const r = await runRollover(newSeason(), load('removed_row'));
  assert.equal(r.status, 'failed');
  assert.match(r.errors.join('\n'), /removed row/);
});

test('season rollover with an archive that edits a deployed row fails', async () => {
  const r = await runRollover(newSeason(), load('edited_past_row'));
  assert.equal(r.status, 'failed');
  assert.match(r.errors.join('\n'), /edited row/);
});

test('season may not go backwards', async () => {
  const r = await runRollover({ ...newSeason(), season: '2025-26' }, load('valid'));
  assert.equal(r.status, 'failed');
  assert.match(r.errors.join('\n'), /season went backwards/);
});

test('same season ignores archives and uses the normal append-only check', () => {
  assert.equal(seasonRollover(load('previous'), load('valid'), '/nonexistent', 'nba', SCHEMA), null);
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
