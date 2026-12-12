// Tests for the flow match check (front-office#429). Run: node --test tools/test_flow_match_check.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { cpSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { formatReport, runMatchCheck } from './flow_match_check.mjs';
import * as nba from './flow-match/adapters/nba.mjs';
import * as nfl from './flow-match/adapters/nfl.mjs';
import * as mlb from './flow-match/adapters/mlb.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const firstArchive = (sport) => readdirSync(join(ROOT, sport, 'web/public/data/flow')).filter((f) => f.endsWith('.json') && !f.startsWith('_')).sort()[0];

/** A scratch web dir holding one of the sport's mirror archives (edited by `edit`) and its model files. */
function scratchWeb(sport, edit = (a) => a) {
  const web = mkdtempSync(join(tmpdir(), `flowmatch-${sport}-`));
  mkdirSync(join(web, 'public/data/flow'), { recursive: true });
  for (const f of ['live_params.json', 'live_wp_model.json']) {
    try { cpSync(join(ROOT, sport, 'web/public/data', f), join(web, 'public/data', f)); } catch { /* not every sport has both */ }
  }
  const name = firstArchive(sport);
  const a = JSON.parse(readFileSync(join(ROOT, sport, 'web/public/data/flow', name), 'utf8'));
  writeFileSync(join(web, 'public/data/flow', name), JSON.stringify(edit(a)));
  writeFileSync(join(web, 'public/data/flow/_state.json'), '{}');
  return web;
}

test('NBA and NFL: the shared layer reproduces every archived play and every golden live value (mirrors)', async () => {
  const results = await runMatchCheck({ sports: ['nba', 'nfl'] });
  for (const r of results) {
    assert.ok(r.archives.checked > 100, `${r.sport}: only ${r.archives.checked} archives checked`);
    assert.ok(r.live.cases > 50, `${r.sport}: only ${r.live.cases} live cases`);
    assert.equal(r.passed, true, formatReport([r]));
  }
});

for (const sport of ['nba', 'nfl']) {
  test(`${sport}: one stored homeWp off by 1e-6 fails, naming the game and the play`, async () => {
    let gameId;
    const web = scratchWeb(sport, (a) => {
      gameId = a.gameId;
      a.plays[10].homeWp += 1e-6;
      return a;
    });
    try {
      const [r] = await runMatchCheck({ sports: [sport], webDirs: { [sport]: web } });
      assert.equal(r.passed, false);
      assert.equal(r.archives.mismatchedPlays, 1);
      assert.equal(r.archives.mismatchedGames[0].gameId, gameId);
      assert.equal(r.archives.mismatchedGames[0].first.order, 10);
      assert.match(formatReport([r]), new RegExp(`FAIL  ${sport}[\\s\\S]*${gameId}`));
      // A looser tolerance accepts it.
      const [loose] = await runMatchCheck({ sports: [sport], webDirs: { [sport]: web }, tolerance: 1e-5 });
      assert.equal(loose.passed, true);
    } finally { rmSync(web, { recursive: true, force: true }); }
  });

  test(`${sport}: an archive that breaks the shared format fails the sport (a lone null homeWp)`, async () => {
    const web = scratchWeb(sport, (a) => { a.plays[3].homeWp = null; return a; });
    try {
      const [r] = await runMatchCheck({ sports: [sport], webDirs: { [sport]: web } });
      assert.equal(r.passed, false);
      assert.equal(r.archives.checked, 0);
      assert.match(r.archives.unreadable[0], /plays\.3\.homeWp: missing although wpInputs are set/);
    } finally { rmSync(web, { recursive: true, force: true }); }
  });

  test(`${sport}: an archive without pre-game inputs is counted, not checked`, async () => {
    const web = scratchWeb(sport, (a) => {
      a.wpInputs = { margin: null, sigma: null };
      for (const p of a.plays) p.homeWp = null;
      return a;
    });
    try {
      const [r] = await runMatchCheck({ sports: [sport], webDirs: { [sport]: web } });
      assert.equal(r.archives.noInputs, 1);
      assert.equal(r.archives.checked, 0);
      assert.equal(r.passed, false, 'nothing checked is not a pass');
    } finally { rmSync(web, { recursive: true, force: true }); }
  });
}

test('a sport with no archive adapter fails with a reason, and no flow folder is an error', async () => {
  const [wnba] = await runMatchCheck({ sports: ['wnba'] });
  assert.equal(wnba.passed, false);
  assert.match(wnba.error, /no archive adapter for wnba/);
  const empty = mkdtempSync(join(tmpdir(), 'flowmatch-empty-'));
  try {
    const [r] = await runMatchCheck({ sports: ['nba'], webDirs: { nba: empty } });
    assert.equal(r.passed, false);
    assert.match(r.archives.error, /no flow archives|missing/);
  } finally { rmSync(empty, { recursive: true, force: true }); }
});

test('NBA adapter possession rules match the NBA repo\'s shared R/TS cases', () => {
  const fx = JSON.parse(readFileSync(join(ROOT, 'nba/tests/fixtures/live/possession_cases.json'), 'utf8'));
  assert.ok(fx.cases.length > 0);
  for (const c of fx.cases) {
    let st = 'none';
    assert.deepEqual(c.plays.map((p) => (st = nba.possessionAfter(st, p))), c.expect, c.name);
  }
  const params = { pointsPerPossession: 1.2, offensiveReboundRate: 0.25 };
  assert.ok(Math.abs(nba.possessionPoints('home', params) - 0.6) < 1e-12);
  assert.ok(Math.abs(nba.possessionPoints('loose_home', params) + 0.3) < 1e-12);
  assert.equal(nba.possessionPoints('none', params), 0);
});

test('NFL adapter: down and distance, field position, and the next-snap rule', () => {
  assert.deepEqual(nfl.parseDownDistance('3rd & 4', 40), { down: 3, ydsToGo: 4 });
  assert.deepEqual(nfl.parseDownDistance('1st & Goal', 7), { down: 1, ydsToGo: 7 });
  assert.equal(nfl.parseDownDistance('1st & Goal', null), null);
  assert.equal(nfl.parseDownDistance('Kickoff', 40), null);
  assert.equal(nfl.yardline100From('KC 29', null, 'home', 'KC', 'BUF'), 71);
  assert.equal(nfl.yardline100From('KC 29', null, 'away', 'KC', 'BUF'), 29);
  assert.equal(nfl.yardline100From('50', null, 'away', 'KC', 'BUF'), 50);
  assert.equal(nfl.yardline100From('KC 29', null, null, 'KC', 'BUF'), null);
  // After a scoring play the next snap is not used: score and clock for it.
  const a = {
    home: { id: '1', abbr: 'KC' }, away: { id: '2', abbr: 'BUF' }, wpInputs: { margin: 3, sigma: 12.6 },
    plays: [
      { period: 1, clockSec: 800, homeScore: 0, awayScore: 0, nfl: { teamId: '1', ballOn: 'KC 25', downDistance: '1st & 10' } },
      { period: 1, clockSec: 780, homeScore: 7, awayScore: 0, nfl: { teamId: '1', ballOn: 'BUF 5', downDistance: '1st & Goal' } },
      { period: 1, clockSec: 770, homeScore: 7, awayScore: 0, nfl: { teamId: '2', ballOn: 'BUF 25', downDistance: '1st & 10' } },
    ],
  };
  const x = nfl.modelInputs(a, { model: { status: 'shipped' } });
  assert.equal(x[0].kind, 'situation');
  assert.deepEqual([x[0].state.poss, x[0].state.yardline100, x[0].state.lead], ['home', 5, 0]);
  assert.equal(x[1].kind, 'situation');
  assert.deepEqual([x[1].state.poss, x[1].state.yardline100, x[1].state.lead], ['away', 75, 7]);
  assert.equal(x[2].kind, 'score_clock', 'newest play: no later snap');
  assert.ok(nfl.modelInputs(a, { model: null }).every((i) => i.kind === 'score_clock'), 'no model: score and clock');
});

// MLB (front-office#434): one real 2026 archive (LAA, 10 innings) written by the MLB repo's
// producer run, and the exported model fixture, which is the same file as the MLB repo's
// public/data/live/live_wp_model.json.
const MLB_SAMPLE = join(ROOT, 'shared-ui/live/flow/_fixtures/mlb_flow_824056.json');
function mlbWeb(edit = (a) => a, editModel = (m) => m) {
  const web = mkdtempSync(join(tmpdir(), 'flowmatch-mlb-'));
  mkdirSync(join(web, 'public/data/flow'), { recursive: true });
  mkdirSync(join(web, 'public/data/live'), { recursive: true });
  const m = JSON.parse(readFileSync(join(ROOT, 'shared-ui/live/wp/_fixtures/mlb_live_wp_model.json'), 'utf8'));
  writeFileSync(join(web, 'public/data/live/live_wp_model.json'), JSON.stringify(editModel(m)));
  writeFileSync(join(web, 'public/data/flow/824056.json'), JSON.stringify(edit(JSON.parse(readFileSync(MLB_SAMPLE, 'utf8')))));
  return web;
}

test('MLB: the shared model reproduces a stored archive and every R golden value', async () => {
  const web = mlbWeb();
  try {
    const [r] = await runMatchCheck({ sports: ['mlb'], webDirs: { mlb: web } });
    assert.equal(r.passed, true, formatReport([r]));
    assert.equal(r.archives.checked, 1);
    assert.equal(r.archives.maxAbsDiff, 0);
    assert.equal(r.live.cases, 140);
  } finally { rmSync(web, { recursive: true, force: true }); }
});

test('MLB: an edited homeWp or an edited runner state fails, naming the game', async () => {
  const cases = [
    [(a) => { a.plays[20].homeWp += 1e-6; return a; }, (m) => m],
    [(a) => { const p = a.plays.find((q) => q.mlb.outs < 3 && q.mlb.bases === 0); p.mlb.bases = 7; return a; }, (m) => m],
  ];
  for (const [edit, editModel] of cases) {
    const web = mlbWeb(edit, editModel);
    try {
      const [r] = await runMatchCheck({ sports: ['mlb'], webDirs: { mlb: web } });
      assert.equal(r.passed, false, formatReport([r]));
      assert.equal(r.archives.mismatchedGames[0]?.gameId, '824056');
    } finally { rmSync(web, { recursive: true, force: true }); }
  }
});

test('MLB adapter: inputs are the state after each play, with the game\'s pre-game inputs', () => {
  const a = JSON.parse(readFileSync(MLB_SAMPLE, 'utf8'));
  const xs = mlb.modelInputs(a);
  assert.equal(xs.length, a.plays.length);
  a.plays.forEach((p, i) => {
    assert.deepEqual(xs[i], {
      state: 'in', pregameHomeProb: a.wpInputs.pregameHomeWp, postseason: false,
      inning: p.period, half: p.mlb.half, outs: p.mlb.outs, bases: p.mlb.bases, lead: p.homeScore - p.awayScore,
    });
  });
  assert.ok(xs.some((x) => x.inning === 10), 'the sample goes to extra innings');
  const last = a.plays.at(-1);
  assert.equal(last.homeWp, last.homeScore > last.awayScore ? 1 : 0);
});
