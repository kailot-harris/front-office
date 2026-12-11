#!/usr/bin/env node
// Tests for tools/check_live_freshness.mjs. The fixture site in
// tools/fixtures/live_freshness/site/ holds the live stamps as they were on
// 2026-12-10 (NBA model stuck at 2026-12-08T14:09:31Z, WNBA and MLB
// off-season). No network: the CLI runs are pointed at that folder, and the
// URL path is exercised with a stub fetch.
//   node --test tools/test_check_live_freshness.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { join, dirname } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { evaluateSport, checkFreshness, parseArgs, formatText, PROBES } from './check_live_freshness.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const script = join(here, 'check_live_freshness.mjs');
const site = join(here, 'fixtures', 'live_freshness', 'site');

function run(...args) {
  const r = spawnSync(process.execPath, [script, '--base', site, ...args], { encoding: 'utf8' });
  return { status: r.status, out: r.stdout + r.stderr };
}

test('the 2026-12-10 state flags NBA, passes NFL, skips the off-season sports', () => {
  const r = run('--now', '2026-12-10T17:00:00Z');
  assert.equal(r.status, 1);
  assert.match(r.out, /\[STALE\] nba: nba model output generated_at 2026-12-08T14:09:31Z is 50\.8h old \(limit 26h\)/);
  assert.match(r.out, /\[OK\] nfl: 18\.9h old/);
  assert.match(r.out, /\[OFFSEASON\] mlb: off-season \(offseason\), .*not alerted/);
  assert.match(r.out, /\[OFFSEASON\] wnba:/);
  assert.match(r.out, />>> ALERT: nba behind on the live site/);
});

test('a site within 26 hours passes', () => {
  const r = run('--now', '2026-12-09T15:00:00Z');
  assert.equal(r.status, 0, r.out);
  assert.doesNotMatch(r.out, /STALE|ALERT/);
});

test('--dry-run reports the alert but exits 0', () => {
  const r = run('--now', '2026-12-10T17:00:00Z', '--dry-run');
  assert.equal(r.status, 0);
  assert.match(r.out, /\[DRY RUN\] would alert: nba/);
});

test('--json gives a summary the PowerShell wrapper can read', () => {
  const r = run('--now', '2026-12-10T17:00:00Z', '--json', '--sports', 'nba,nfl');
  const s = JSON.parse(r.out);
  assert.equal(s.ok, false);
  assert.deepEqual(s.failing, ['nba']);
  assert.equal(s.results.find((x) => x.sport === 'nba').status, 'stale');
});

test('--offseason-max-age-hours makes off-season sports alertable', () => {
  const r = run('--now', '2026-12-10T17:00:00Z', '--sports', 'mlb', '--offseason-max-age-hours', '72');
  assert.equal(r.status, 1);
  assert.match(r.out, /\[STALE\] mlb: .*limit 72h/);
});

test('usage errors exit 2', () => {
  assert.equal(run('--sports', 'cfb').status, 2);
  assert.equal(run('--max-age-hours', 'soon').status, 2);
  assert.equal(run('--bogus').status, 2);
});

test('an unreadable probe on an in-season sport is an error, not a pass', () => {
  const r = evaluateSport({ sport: 'nba', probe: new Error('HTTP 404 for nba/data/projections_diagnostics.json'),
    digest: { season_state: 'regular' }, now: new Date('2026-12-10T00:00:00Z'), maxAgeHours: 26 });
  assert.equal(r.status, 'error');
  assert.match(r.reason, /probe unreadable: HTTP 404/);
});

test('a missing generated_at is an error', () => {
  const r = evaluateSport({ sport: 'nfl', probe: { model: 'x' }, digest: { season_state: 'regular' },
    now: new Date('2026-12-10T00:00:00Z'), maxAgeHours: 26 });
  assert.equal(r.status, 'error');
});

test('an unreadable digest counts as in season, so the sport is still checked', () => {
  const r = evaluateSport({ sport: 'wnba', probe: { generated_at: '2026-12-01T00:00:00Z' }, digest: new Error('HTTP 500'),
    now: new Date('2026-12-10T00:00:00Z'), maxAgeHours: 26 });
  assert.equal(r.in_season, true);
  assert.equal(r.status, 'stale');
  assert.match(r.season_note, /treated as in season/);
});

test('postseason and preseason are in season', () => {
  for (const state of ['postseason', 'preseason', 'regular']) {
    const r = evaluateSport({ sport: 'nba', probe: { generated_at: '2026-12-01T00:00:00Z' }, digest: { season_state: state },
      now: new Date('2026-12-10T00:00:00Z'), maxAgeHours: 26 });
    assert.equal(r.status, 'stale', state);
  }
});

test('URL base reads the same probe files fo_deploy.ps1 verify reads, cache-busted', async () => {
  const seen = [];
  const fetchStub = async (url) => {
    seen.push(String(url));
    const path = new URL(url).pathname;
    const body = path.endsWith('landing_digest.json') ? { season_state: 'regular' } : { generated_at: '2026-12-10T13:00:00Z' };
    return { ok: true, status: 200, text: async () => JSON.stringify(body) };
  };
  const opts = parseArgs(['--now', '2026-12-10T15:00:00Z']);
  const s = await checkFreshness(opts, fetchStub);
  assert.equal(s.ok, true);
  assert.ok(seen.some((u) => u.startsWith('https://kailot-harris.github.io/front-office/nfl/data/model_diagnostics.json?fresh=')));
  assert.ok(seen.some((u) => u.startsWith('https://kailot-harris.github.io/front-office/nba/data/projections_diagnostics.json?fresh=')));
  assert.deepEqual(Object.keys(PROBES).sort(), ['mlb', 'nba', 'nfl', 'wnba']);
  assert.match(formatText(s), /\[OK\] nba/);
});

test('a failed HTTP fetch for an in-season sport fails the check', async () => {
  const fetchStub = async () => ({ ok: false, status: 404, text: async () => '' });
  const s = await checkFreshness(parseArgs(['--sports', 'nba']), fetchStub);
  assert.equal(s.ok, false);
  assert.equal(s.results[0].status, 'error');
});
