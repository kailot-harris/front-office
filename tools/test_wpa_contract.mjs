#!/usr/bin/env node
/**
 * Tests for gate 6 (Win Probability Added contract, front-office#342) in
 * scripts/wpa_check.mjs, called by scripts/predeploy_gate.mjs.
 *
 * Fixtures in tools/fixtures/wpa/: season_valid.json and game_valid.json pass;
 * *_bad_shape.json break the schema; *_sum_broken.json break the sum-to-team
 * rule (player values in a game, or a season, do not add up to the team's
 * win-probability change). Fixtures only, no network.
 *
 * Usage: node tools/test_wpa_contract.mjs
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  checkGameContent,
  checkSeasonContent,
  checkWpaFiles,
  loadGameSchema,
  loadSeasonSchema,
  parseArgs,
  tolerance,
  validateAgainstSchema,
} from '../scripts/wpa_check.mjs';
import { checkBettingTerms, findBetTermsInText, scanJsonFileForBetTerms } from '../scripts/predeploy_gate.mjs';

const __dirname = dirname(fileURLToPath(import.meta.url));
const FIX = join(__dirname, 'fixtures', 'wpa');
const fixturePath = (name) => join(FIX, `${name}.json`);
const load = (name) => JSON.parse(readFileSync(fixturePath(name), 'utf-8'));
const SEASON_SCHEMA = loadSeasonSchema();
const GAME_SCHEMA = loadGameSchema();
const SCRIPT = join(__dirname, '..', 'scripts', 'wpa_check.mjs');
const FIXTURES = ['season_valid', 'season_bad_shape', 'season_sum_broken', 'game_valid', 'game_bad_shape', 'game_sum_broken'];

const tests = [];
const test = (name, fn) => tests.push({ name, fn });

/**
 * Run gate 6 over a temp tree. `layout` = { sport: { season?: fixture, games?: [fixture, ...] } }.
 * Game fixtures are written as wpa_games/<game_id>.json.
 */
function runGate(layout) {
  const root = mkdtempSync(join(tmpdir(), 'fo-wpa-gate-'));
  try {
    for (const [sport, { season, games = [] }] of Object.entries(layout)) {
      const data = join(root, sport, 'web', 'public', 'data');
      if (season) {
        mkdirSync(data, { recursive: true });
        copyFileSync(fixturePath(season), join(data, 'player_wpa.json'));
      }
      for (const g of games) {
        mkdirSync(join(data, 'wpa_games'), { recursive: true });
        copyFileSync(fixturePath(g), join(data, 'wpa_games', `${load(g).game_id}.json`));
      }
    }
    return checkWpaFiles(root);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}
const nba = (res) => res.sports.find((s) => s.sport === 'nba');
const errs = (r) => r.errors.join('\n');

// --- Success criteria cases ---------------------------------------------

test('valid season and game fixtures validate against their schemas', () => {
  assert.deepEqual(validateAgainstSchema(load('season_valid'), SEASON_SCHEMA), []);
  assert.deepEqual(validateAgainstSchema(load('game_valid'), GAME_SCHEMA), []);
});

test('valid fixtures pass the gate (season + per-game)', () => {
  const res = runGate({ nba: { season: 'season_valid', games: ['game_valid'] } });
  assert.equal(nba(res).status, 'ok', errs(nba(res)));
  assert.equal(nba(res).gamesChecked, 1);
  assert.equal(res.blocked, false);
});

test('bad-shape season fixture fails on the schema', () => {
  const res = runGate({ nba: { season: 'season_bad_shape' } });
  assert.equal(res.blocked, true);
  const e = errs(nba(res));
  for (const needle of ['$.schema_version', 'missing required key "wpa_neutral_total"', '$.players[1].games', '$.players[2].wpa_total_percentile_league']) {
    assert.ok(e.includes(needle), `expected "${needle}" in:\n${e}`);
  }
});

test('bad-shape game fixture fails on the schema', () => {
  const res = runGate({ nba: { games: ['game_bad_shape'] } });
  assert.equal(res.blocked, true);
  const e = errs(nba(res));
  for (const needle of ['missing required key "excitement"', '$.home_wp_start must be <= 1', '$.players[1].wpa_total expected number', 'unexpected key "extra_note"']) {
    assert.ok(e.includes(needle), `expected "${needle}" in:\n${e}`);
  }
});

test('game where player values do not sum to the team change fails (sum to team)', () => {
  const res = runGate({ nba: { games: ['game_sum_broken'] } });
  assert.equal(res.blocked, true);
  const e = nba(res).errors;
  assert.equal(e.length, 1, e.join('\n'));
  assert.ok(e[0].includes('sum to team failed for HOM') && e[0].includes('off by 0.1'), e[0]);
});

test('season where player totals do not sum to the team change fails (sum to team)', () => {
  const res = runGate({ nba: { season: 'season_sum_broken' } });
  assert.equal(res.blocked, true);
  assert.ok(nba(res).errors.some((x) => x.includes('sum to team failed for AWY')), errs(nba(res)));
});

test('sport with no files warns, does not block (exit 0)', () => {
  const res = runGate({ nba: { season: 'season_valid', games: ['game_valid'] } });
  for (const sport of ['mlb', 'nfl', 'wnba']) {
    const s = res.sports.find((r) => r.sport === sport);
    assert.equal(s.status, 'missing');
    assert.deepEqual(s.errors, []);
    assert.ok(s.warnings[0].startsWith('no '), s.warnings[0]);
  }
  const none = runGate({});
  assert.equal(none.blocked, false);
  assert.ok(none.sports.every((s) => s.status === 'missing'));
});

test('season file without per-game files passes with a warning', () => {
  const res = runGate({ nba: { season: 'season_valid' } });
  assert.equal(nba(res).status, 'ok', errs(nba(res)));
  assert.ok(nba(res).warnings.some((w) => w.includes('wpa_games/ yet')));
});

// --- Rounding --------------------------------------------------------------

test('sum to team allows rounding to 4 decimals, not more', () => {
  const g = load('game_valid');
  g.teams[0].unattributed = -0.0601; // 5 terms + 2: tolerance 0.00035
  assert.deepEqual(checkGameContent(g, { schema: GAME_SCHEMA }).errors, []);
  g.teams[0].unattributed = -0.0610;
  assert.ok(checkGameContent(g, { schema: GAME_SCHEMA }).errors[0].includes('sum to team failed for HOM'));
  assert.ok(tolerance(5) < 0.0003);
});

// --- Game rules --------------------------------------------------------------

const gameErrors = (mutate, opts = {}) => {
  const g = load('game_valid');
  mutate(g);
  return checkGameContent(g, { schema: GAME_SCHEMA, ...opts }).errors;
};

test('part sums: wpa_total and wpa_neutral_total must equal their parts', () => {
  assert.ok(gameErrors((g) => { g.players[0].wpa_neutral_total = 0.5; })[0].includes('wpa_neutral_total 0.5 does not equal'));
  const e = gameErrors((g) => { g.players[3].wpa_defense_shared = -0.15; });
  assert.ok(e.some((x) => x.includes('wpa_total -0.15 does not equal')), e.join('\n'));
});

test('parts_available: a part the league cannot fill is null everywhere', () => {
  const noShared = (g) => {
    g.parts_available.defense_shared = false;
    for (const p of g.players) {
      p.wpa_offense += p.wpa_defense_shared; // keep totals unchanged
      p.wpa_neutral_offense += p.wpa_neutral_defense_shared;
      p.wpa_defense_shared = null;
      p.wpa_neutral_defense_shared = null;
    }
  };
  assert.deepEqual(gameErrors(noShared), []);
  assert.ok(gameErrors((g) => { g.parts_available.defense_shared = false; })[0].includes('must be null'));
  assert.ok(gameErrors((g) => { g.players[0].wpa_offense = null; })[0].includes('parts_available.offense is true'));
});

test('team rows: wp_change follows home_wp_start/home_wp_end; codes must match', () => {
  assert.ok(gameErrors((g) => { g.teams[1].wp_change = 0.4; })[0].includes('away wp_change'));
  assert.ok(gameErrors((g) => { g.teams[0].team = 'XXX'; })[0].includes('home team row'));
  assert.ok(gameErrors((g) => { g.players[0].team = 'XXX'; }).some((x) => x.includes('neither home nor away')));
});

test('excitement, peak importance and biggest swing must match the moments', () => {
  assert.ok(gameErrors((g) => { g.excitement.total_movement = 1.0; })[0].includes('total_movement'));
  assert.ok(gameErrors((g) => { g.excitement.lead_changes = 3; })[0].includes('lead_changes 3 should be 4'));
  assert.ok(gameErrors((g) => { g.moment_importance.peak_order = 3; })[0].includes('not the peak'));
  assert.ok(gameErrors((g) => { g.moment_importance.peak = 3.5; })[0].includes('peak 3.5'));
  const swing = gameErrors((g) => {
    Object.assign(g.biggest_swing, { order: 3, clock_sec: 60, home_wp_before: 0.55, home_wp_after: 0.3, home_wp_change: -0.25, team: 'AWY' });
  });
  assert.ok(swing[0].includes('largest move is 0.55'), swing.join('\n'));
  assert.ok(gameErrors((g) => { g.biggest_swing.team = 'AWY'; })[0].includes('HOM gained'));
  assert.ok(gameErrors((g) => { g.moment_importance.moments[5].home_wp = 0.95; }).some((x) => x.includes('home_wp_end')));
  assert.ok(gameErrors((g) => { g.moment_importance.moments[2].order = 1; }).some((x) => x.includes('is not after')));
});

test('a game whose curve never moves has biggest_swing null', () => {
  const flat = (g) => {
    g.home_wp_start = 1;
    g.teams[0].wp_change = 0; g.teams[1].wp_change = 0;
    g.teams[0].unattributed = -0.46; g.teams[1].unattributed = 0.35;
    for (const m of g.moment_importance.moments) m.home_wp = 1;
    g.excitement = { total_movement: 0, lead_changes: 0 };
    g.biggest_swing = null;
  };
  assert.deepEqual(gameErrors(flat), []);
  assert.ok(gameErrors((g) => { g.biggest_swing = null; }).some((x) => x.includes('biggest_swing is null')));
});

test('sport must match its folder; file must be named after game_id', () => {
  assert.ok(gameErrors(() => {}, { sport: 'wnba' })[0].includes('published under wnba/'));
  assert.ok(gameErrors(() => {}, { fileName: 'other.json' })[0].includes('expected fixture-0001.json'));
});

// --- Season rules ------------------------------------------------------------

const seasonErrors = (mutate) => {
  const s = load('season_valid');
  mutate(s);
  return checkSeasonContent(s, { schema: SEASON_SCHEMA }).errors;
};

test('season: per-game and season_share follow wpa_total', () => {
  assert.ok(seasonErrors((s) => { s.players[0].wpa_per_game = 0.65; })[0].includes('wpa_per_game'));
  assert.ok(seasonErrors((s) => { s.players[0].season_share = 0.65; })[0].includes('season_share'));
  assert.ok(seasonErrors((s) => { s.season_games = 41; })[0].includes('season_share'));
});

test('season: reliability rule keeps percentiles and z-scores null below 0.7', () => {
  const rank = (s) => {
    Object.assign(s.players[0], {
      wpa_total_percentile_league: 99, wpa_total_z_league: 2.1,
      wpa_total_percentile_position: 98, wpa_total_z_position: 1.9,
    });
  };
  assert.ok(seasonErrors(rank)[0].includes('below 0.7'));
  assert.ok(seasonErrors((s) => { rank(s); s.reliability.split_half_agreement = 0.62; })[0].includes('not ranked'));
  assert.deepEqual(seasonErrors((s) => { rank(s); s.reliability.split_half_agreement = 0.74; }), []);
  assert.ok(seasonErrors((s) => { rank(s); s.reliability.split_half_agreement = 0.74; s.reliability.sample_minimum = 500; })[0].includes('below sample_minimum'));
  assert.ok(seasonErrors((s) => { rank(s); s.reliability.split_half_agreement = 0.74; s.players[0].wpa_total_z_league = null; })[0].includes('both be null'));
});

test('season: rows, teams and top_games', () => {
  assert.ok(seasonErrors((s) => { s.players.push({ ...s.players[4] }); }).some((x) => x.includes('duplicate row')));
  assert.ok(seasonErrors((s) => { s.players[0].team = 'NEW'; }).some((x) => x.includes('not in teams')));
  assert.ok(seasonErrors((s) => { s.players[0].games = 3; s.players[0].wpa_per_game = 0.2167; }).some((x) => x.includes("more than the team's")));
  assert.ok(seasonErrors((s) => { s.players[0].top_games.reverse(); }).some((x) => x.includes('largest first')));
  assert.ok(seasonErrors((s) => { s.players[2].top_games.push({ game_id: 'fixture-0002', game_date: '2026-12-05', wpa_total: 0 }); }).some((x) => x.includes('played 1')));
  assert.ok(seasonErrors((s) => { s.through_date = '2026-12-09'; })[0].includes('after generated_at'));
});

test('validator refuses schema keywords it does not implement', () => {
  assert.throws(() => validateAgainstSchema(1, { oneOf: [] }), /unsupported schema keyword "oneOf"/);
  assert.throws(() => validateAgainstSchema(1, { $ref: '#/$defs/nope' }), /unresolvable/);
});

// --- Gate 4 (betting terms) over the new files -----------------------------

function collectSchemaKeys(schema, out = new Set()) {
  if (Array.isArray(schema)) { schema.forEach((s) => collectSchemaKeys(s, out)); return out; }
  if (schema && typeof schema === 'object') {
    for (const [k, v] of Object.entries(schema)) {
      if (k === 'properties' || k === '$defs') Object.keys(v).forEach((name) => out.add(name));
      collectSchemaKeys(v, out);
    }
  }
  return out;
}

test('contract key names, schemas, fixtures and doc pass betting-term gate 4', () => {
  const keys = new Set([...collectSchemaKeys(SEASON_SCHEMA), ...collectSchemaKeys(GAME_SCHEMA)]);
  assert.ok(keys.has('wpa_defense_shared') && keys.has('biggest_swing'));
  for (const k of keys) assert.deepEqual(findBetTermsInText(k), [], `banned term in key ${k}`);
  for (const name of FIXTURES) assert.deepEqual(scanJsonFileForBetTerms(fixturePath(name)), [], name);
  const repo = join(__dirname, '..');
  for (const f of ['schemas/player_wpa.schema.json', 'schemas/wpa_game.schema.json']) {
    assert.deepEqual(scanJsonFileForBetTerms(join(repo, f)), [], f);
  }
  const doc = readFileSync(join(repo, 'docs', 'win-probability-added.md'), 'utf-8');
  assert.deepEqual(findBetTermsInText(doc), [], 'banned term in docs/win-probability-added.md');
});

test('gate 4 run over a sport tree with WPA files is clean and scans them', () => {
  const root = mkdtempSync(join(tmpdir(), 'fo-wpa-bet-'));
  try {
    for (const sport of ['mlb', 'nba', 'nfl', 'wnba']) {
      const data = join(root, sport, 'web', 'public', 'data');
      mkdirSync(join(data, 'wpa_games'), { recursive: true });
      copyFileSync(fixturePath('season_valid'), join(data, 'player_wpa.json'));
      copyFileSync(fixturePath('game_valid'), join(data, 'wpa_games', 'fixture-0001.json'));
    }
    mkdirSync(join(root, 'schemas'));
    copyFileSync(join(__dirname, '..', 'schemas', 'player_wpa.schema.json'), join(root, 'schemas', 'player_wpa.schema.json'));
    copyFileSync(join(__dirname, '..', 'schemas', 'wpa_game.schema.json'), join(root, 'schemas', 'wpa_game.schema.json'));
    const res = checkBettingTerms(root);
    assert.equal(res.filesScanned, 10);
    assert.deepEqual(res.hits, []);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('gate 4 catches a banned word inside a WPA file and a schema', () => {
  const root = mkdtempSync(join(tmpdir(), 'fo-wpa-bet-'));
  try {
    const g = load('game_valid');
    g.biggest_swing.description = 'Point spread covered on the final shot';
    const data = join(root, 'nba', 'web', 'public', 'data', 'wpa_games');
    mkdirSync(data, { recursive: true });
    writeFileSync(join(data, 'fixture-0001.json'), JSON.stringify(g));
    mkdirSync(join(root, 'schemas'));
    writeFileSync(join(root, 'schemas', 'x.schema.json'), JSON.stringify({ properties: { market_odds: {} } }));
    const res = checkBettingTerms(root);
    const files = new Set(res.hits.map((h) => h.file.split('\\').join('/')));
    assert.ok(files.has('nba/web/public/data/wpa_games/fixture-0001.json'), [...files].join(','));
    assert.ok(files.has('schemas/x.schema.json'), [...files].join(','));
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});


// --- Single sport repo from outside (#357) ---------------------------------

test('parseArgs: root folder or --sport/--repo', () => {
  assert.deepEqual(parseArgs(['--sport', 'nba', '--repo', 'x'], '/w').sports, ['nba']);
  assert.ok(parseArgs(['--sport', 'nba', '--repo', 'x'], '/w').sportDirs.nba.endsWith('x'));
  assert.ok(parseArgs(['--repo', 'x']).error);
  assert.ok(parseArgs(['--sport', 'nhl', '--repo', 'x']).error);
  assert.ok(parseArgs(['--bogus']).error);
  assert.deepEqual(parseArgs([], '/w').sports, ['mlb', 'nba', 'nfl', 'wnba']);
});

test('CLI --sport/--repo checks one sport repo laid out as web/public/data/: exit 0 clean, 1 broken, 2 bad arguments', () => {
  const repo = (season, game) => {
    const dir = mkdtempSync(join(tmpdir(), 'fo-wpa-repo-'));
    const data = join(dir, 'web', 'public', 'data');
    mkdirSync(join(data, 'wpa_games'), { recursive: true });
    copyFileSync(fixturePath(season), join(data, 'player_wpa.json'));
    copyFileSync(fixturePath(game), join(data, 'wpa_games', `${load(game).game_id}.json`));
    return dir;
  };
  const good = repo('season_valid', 'game_valid');
  const bad = repo('season_valid', 'game_sum_broken');
  try {
    const sport = load('season_valid').sport;
    const run = (...args) => spawnSync(process.execPath, [SCRIPT, ...args], { encoding: 'utf-8', cwd: tmpdir() });
    const ok = run('--sport', sport, '--repo', good);
    assert.equal(ok.status, 0, ok.stdout + ok.stderr);
    assert.ok(ok.stdout.startsWith(`OK ${sport} (1 game file(s))`), ok.stdout);
    assert.equal(run('--sport', sport, '--repo', bad).status, 1);
    assert.equal(run('--repo', good).status, 2);
    assert.equal(checkWpaFiles(null, { sports: [sport], sportDirs: { [sport]: good } }).blocked, false);
  } finally {
    rmSync(good, { recursive: true, force: true });
    rmSync(bad, { recursive: true, force: true });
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
