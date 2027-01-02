// Unit tests for shared-ui/live/flow/runLabels.js and Variant A FlowChart/GameFlowReplay
// integration (front-office#482). Run: node --test tools/test_run_labels.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  BIG_SWING_PP,
  COMEBACK_MIN_SEC_LEFT,
  DEFAULT_MIN_RUN_POINTS,
  computeComebackPace,
  detectUnansweredRuns,
  formatMinSec,
  formatRunWpSummary,
  formatSignedPp,
  isPinnedWp,
} from '../shared-ui/live/flow/runLabels.js';
import { flowPoints } from '../shared-ui/live/flow/replay.js';
import { isArchiveFileName } from '../shared-ui/live/flow/archive.js';
import { findBetTermsInText } from '../scripts/predeploy_gate.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const FLOW_DIR = join(ROOT, 'shared-ui', 'live', 'flow');

const makePlay = (order, { period = 1, clockSec = 720 - order * 10, homeScore = 0, awayScore = 0, homeWp = 0.5, text = 'play' } = {}) => ({
  order,
  period,
  clockSec,
  wallclock: null,
  homeScore,
  awayScore,
  side: null,
  type: 'shot',
  text,
  scoring: true,
  athleteIds: [],
  homeWp,
});

const makePoints = (plays, stepSec = 20) =>
  plays.map((p, i) => ({ index: i, x: i * stepSec, margin: p.homeScore - p.awayScore, wp: p.homeWp }));

test('default constants match owner decision on #482', () => {
  assert.equal(DEFAULT_MIN_RUN_POINTS, 10);
  assert.equal(BIG_SWING_PP, 15);
  assert.equal(COMEBACK_MIN_SEC_LEFT, 60);
});

test('detectUnansweredRuns enforces 10-0+ default threshold and detects home & away runs', () => {
  const plays = [
    makePlay(0, { homeScore: 0, awayScore: 0, homeWp: 0.50 }),
    // 9-0 home run (below default 10)
    makePlay(1, { homeScore: 3, awayScore: 0, homeWp: 0.55 }),
    makePlay(2, { homeScore: 6, awayScore: 0, homeWp: 0.60 }),
    makePlay(3, { homeScore: 9, awayScore: 0, homeWp: 0.65 }),
    // Away breaks run and goes on a 12-0 run with a non-scoring play in the middle
    makePlay(4, { homeScore: 9, awayScore: 3, homeWp: 0.58 }),
    makePlay(5, { homeScore: 9, awayScore: 6, homeWp: 0.50 }),
    makePlay(6, { homeScore: 9, awayScore: 6, homeWp: 0.49, text: 'rebound' }),
    makePlay(7, { homeScore: 9, awayScore: 9, homeWp: 0.42 }),
    makePlay(8, { homeScore: 9, awayScore: 12, homeWp: 0.34 }),
    // Home breaks away run and goes on a 10-0 run
    makePlay(9, { homeScore: 12, awayScore: 12, homeWp: 0.44 }),
    makePlay(10, { homeScore: 15, awayScore: 12, homeWp: 0.54 }),
    makePlay(11, { homeScore: 17, awayScore: 12, homeWp: 0.60 }),
    makePlay(12, { homeScore: 19, awayScore: 12, homeWp: 0.66 }),
    makePlay(13, { homeScore: 19, awayScore: 12, homeWp: 0.66, text: 'timeout' }),
  ];
  const points = makePoints(plays);

  const runs = detectUnansweredRuns(plays, { points });
  assert.equal(runs.length, 2);

  // Away 12-0 run (indices 4..8, preIdx = 3 where homeWp = 0.65 -> awayWp = 35%)
  assert.equal(runs[0].team, 'away');
  assert.equal(runs[0].points, 12);
  assert.equal(runs[0].startIdx, 4);
  assert.equal(runs[0].endIdx, 8);
  assert.equal(runs[0].startX, points[4].x);
  assert.equal(runs[0].endX, points[8].x);
  assert.equal(runs[0].startTeamWp, 35.0);
  assert.equal(runs[0].endTeamWp, 66.0);
  assert.equal(runs[0].deltaWp, 31.0);
  assert.equal(runs[0].isBigSwing, true);
  assert.equal(runs[0].active, false);

  // Home 10-0 run (indices 9..12; non-scoring play 13 does not advance endIdx, remains active)
  assert.equal(runs[1].team, 'home');
  assert.equal(runs[1].points, 10);
  assert.equal(runs[1].startIdx, 9);
  assert.equal(runs[1].endIdx, 12);
  assert.equal(runs[1].startTeamWp, 34.0);
  assert.equal(runs[1].endTeamWp, 66.0);
  assert.equal(runs[1].deltaWp, 32.0);
  assert.equal(runs[1].isBigSwing, true);
  assert.equal(runs[1].active, true);

  // Lowering minPoints to 8 surfaces the opening 9-0 run too
  const runs8 = detectUnansweredRuns(plays, { minPoints: 8, points });
  assert.equal(runs8.length, 3);
  assert.equal(runs8[0].points, 9);
  assert.equal(runs8[0].team, 'home');
});

// Feed rows whose running score drops and then recovers (NBA_analytics#687). Scores are
// [home, away]; a row marked true is a made basket, any other row only carries the score.
const scoreRows = (rows) =>
  rows.map(([homeScore, awayScore, scoring = false], order) => ({ ...makePlay(order, { homeScore, awayScore }), scoring }));
const runSummary = (rows, options) => detectUnansweredRuns(scoreRows(rows), options).map((r) => [r.team, r.points, r.startIdx, r.endIdx]);

test('a score that drops and recovers does not turn a 6-0 run into a 10-0 run', () => {
  const rows = [
    [49, 55, true],
    [51, 55, true],
    [49, 55],
    [51, 55],
    [49, 55],
    [51, 55],
    [53, 55, true],
    [55, 55, true],
    [55, 56, true],
  ];
  assert.deepEqual(runSummary(rows, { minPoints: 6 }), [['home', 6, 1, 7]]);
  assert.deepEqual(runSummary(rows).filter(([team]) => team === 'home'), []);
});

test('the other team dropping and recovering does not end a run', () => {
  const rows = [
    [20, 30, true],
    [25, 30, true],
    [25, 28],
    [25, 30],
    [31, 30, true],
    [31, 32, true],
  ];
  assert.deepEqual(runSummary(rows), [['home', 11, 1, 4]]);
});

test('both scores dropping and recovering together does not end a run', () => {
  const rows = [
    [20, 30, true],
    [25, 30, true],
    [20, 28],
    [25, 30],
    [31, 30, true],
    [31, 32, true],
  ];
  assert.deepEqual(runSummary(rows), [['home', 11, 1, 4]]);
});

test('a basket shown too early on another row does not end the other run', () => {
  const rows = [
    [20, 30, true],
    [25, 30, true],
    [25, 32],
    [25, 30],
    [31, 30, true],
    [31, 32, true],
  ];
  assert.deepEqual(runSummary(rows), [['home', 11, 1, 4]]);
});

test('real games whose stored score drops and recovers list no false 10-0 run', () => {
  // 401937097 is a real 8-0 run and 401937101 a real 4-0 run, counted from the made baskets.
  for (const id of ['401937097', '401937101']) {
    const { plays } = JSON.parse(readFileSync(join(ROOT, 'nba', 'web', 'public', 'data', 'flow', `${id}.json`), 'utf8'));
    assert.deepEqual(detectUnansweredRuns(plays), [], id);
  }
});

test('detectUnansweredRuns is strictly causal at every upToIndex (zero lookahead)', () => {
  const plays = [
    makePlay(0, { homeScore: 0, awayScore: 0, homeWp: 0.50 }),
    makePlay(1, { homeScore: 3, awayScore: 0, homeWp: 0.55 }),
    makePlay(2, { homeScore: 6, awayScore: 0, homeWp: 0.60 }),
    makePlay(3, { homeScore: 10, awayScore: 0, homeWp: 0.68 }),
    makePlay(4, { homeScore: 13, awayScore: 0, homeWp: 0.74 }),
    makePlay(5, { homeScore: 13, awayScore: 2, homeWp: 0.70 }),
  ];
  const points = makePoints(plays);

  for (let k = 0; k < plays.length; k++) {
    const withFull = detectUnansweredRuns(plays, { upToIndex: k, points });
    const withPrefix = detectUnansweredRuns(plays.slice(0, k + 1), { points: points.slice(0, k + 1) });
    assert.deepEqual(withFull, withPrefix, `causal mismatch at index ${k}`);
  }

  // At index 2 (only 6-0 so far), no 10-0+ run yet even though plays[3..4] extend it to 13-0
  assert.equal(detectUnansweredRuns(plays, { upToIndex: 2, points }).length, 0);
  // At index 3 (10-0 so far), reports 10-0 active with WP at index 3 (68%), not index 4 (74%)
  const at3 = detectUnansweredRuns(plays, { upToIndex: 3, points });
  assert.equal(at3.length, 1);
  assert.equal(at3[0].points, 10);
  assert.equal(at3[0].endIdx, 3);
  assert.equal(at3[0].endTeamWp, 68.0);
  assert.equal(at3[0].active, true);
  // At index 5 (opponent scored), run is no longer active
  const at5 = detectUnansweredRuns(plays, { upToIndex: 5, points });
  assert.equal(at5[0].points, 13);
  assert.equal(at5[0].active, false);
});

test('closing plays pinned to homeWp 0 or 1 are excluded from run WP deltas', () => {
  assert.equal(isPinnedWp(0), true);
  assert.equal(isPinnedWp(1), true);
  assert.equal(isPinnedWp(0.5), false);
  assert.equal(isPinnedWp(null), false);

  // Run whose tail ends on closing plays pinned to 1.0
  const plays = [
    makePlay(0, { homeScore: 90, awayScore: 90, homeWp: 0.52 }),
    makePlay(1, { homeScore: 94, awayScore: 90, homeWp: 0.72 }),
    makePlay(2, { homeScore: 97, awayScore: 90, homeWp: 0.89 }),
    makePlay(3, { homeScore: 100, awayScore: 90, homeWp: 1.0 }),
    makePlay(4, { homeScore: 102, awayScore: 90, homeWp: 1.0 }),
  ];
  const runs = detectUnansweredRuns(plays);
  assert.equal(runs.length, 1);
  assert.equal(runs[0].points, 12);
  // End WP walks back from pinned plays 4 and 3 to last unpinned play 2 (0.89)
  assert.equal(runs[0].startTeamWp, 52.0);
  assert.equal(runs[0].endTeamWp, 89.0);
  assert.equal(runs[0].deltaWp, 37.0);

  // Run occurring entirely within pinned 0.0 / 1.0 closing plays yields null WP delta
  const pinnedOnly = [
    makePlay(0, { homeScore: 100, awayScore: 80, homeWp: 1.0 }),
    makePlay(1, { homeScore: 105, awayScore: 80, homeWp: 1.0 }),
    makePlay(2, { homeScore: 110, awayScore: 80, homeWp: 1.0 }),
  ];
  const pinnedRuns = detectUnansweredRuns(pinnedOnly);
  assert.equal(pinnedRuns.length, 1);
  assert.equal(pinnedRuns[0].startTeamWp, null);
  assert.equal(pinnedRuns[0].endTeamWp, null);
  assert.equal(pinnedRuns[0].deltaWp, null);
  assert.equal(formatRunWpSummary(pinnedRuns[0]), null);

  // Archive with null homeWp still detects runs with null WP delta
  const noWp = [
    makePlay(0, { homeScore: 0, awayScore: 0, homeWp: null }),
    makePlay(1, { homeScore: 10, awayScore: 0, homeWp: null }),
  ];
  const noWpRuns = detectUnansweredRuns(noWp);
  assert.equal(noWpRuns.length, 1);
  assert.equal(noWpRuns[0].deltaWp, null);
});

test('computeComebackPace hides in final 60 seconds and formats descriptive score/clock text', () => {
  const plays = [
    makePlay(0, { homeScore: 60, awayScore: 50 }), // x = 2100 (13:00 left)
    makePlay(1, { homeScore: 66, awayScore: 60 }), // x = 2400 (8:00 left, away gained 4 over 5.0 min -> 0.8/min)
    makePlay(2, { homeScore: 70, awayScore: 70 }), // x = 2700 (3:00 left, tied)
    makePlay(3, { homeScore: 75, awayScore: 70 }), // x = 2819 (1:01 left -> shown)
    makePlay(4, { homeScore: 75, awayScore: 70 }), // x = 2820 (1:00 left -> hidden)
    makePlay(5, { homeScore: 77, awayScore: 70 }), // x = 2860 (0:20 left -> hidden)
  ];
  const xs = [2100, 2400, 2700, 2819, 2820, 2860];
  const points = plays.map((p, i) => ({ index: i, x: xs[i], margin: p.homeScore - p.awayScore, wp: p.homeWp }));
  const totalX = 2880;

  // Trailing with 5-minute lookback gain
  const p1 = computeComebackPace(plays, points, { index: 1, totalX, homeAbbr: 'PHI', awayAbbr: 'CLE' });
  assert.ok(p1);
  assert.equal(p1.tied, false);
  assert.equal(p1.trailingTeam, 'away');
  assert.equal(p1.deficit, 6);
  assert.equal(p1.requiredPerMin, 0.8);
  assert.equal(p1.recentElapsedMin, 5.0);
  assert.equal(p1.recentRatePerMin, 0.8);
  assert.match(p1.text, /^CLE trail by 6 with 8:00 left\. To draw level they need to outscore PHI by 0\.8 a minute\./);
  assert.match(p1.text, /Over the last 5\.0 min they have outscored PHI by 0\.8 a minute\./);
  assert.deepEqual(findBetTermsInText(p1.text), []);
  assert.doesNotMatch(p1.text, /\b(trend|momentum|forecast|predict|likely|odds)\b/i);

  // Tied game
  const p2 = computeComebackPace(plays, points, { index: 2, totalX, homeAbbr: 'PHI', awayAbbr: 'CLE' });
  assert.ok(p2);
  assert.equal(p2.tied, true);
  assert.equal(p2.text, 'Tied at 70–70 with 3:00 left.');

  // 61 seconds left -> still shown
  const p3 = computeComebackPace(plays, points, { index: 3, totalX, homeAbbr: 'PHI', awayAbbr: 'CLE' });
  assert.ok(p3);
  assert.equal(p3.secLeft, 61);

  // 60 seconds left and 20 seconds left -> hidden (null)
  assert.equal(computeComebackPace(plays, points, { index: 4, totalX, homeAbbr: 'PHI', awayAbbr: 'CLE' }), null);
  assert.equal(computeComebackPace(plays, points, { index: 5, totalX, homeAbbr: 'PHI', awayAbbr: 'CLE' }), null);
});

test('formatting helpers produce expected strings', () => {
  assert.equal(formatMinSec(0), '0:00');
  assert.equal(formatMinSec(65), '1:05');
  assert.equal(formatSignedPp(24.4), '+24 pp');
  assert.equal(formatSignedPp(-3.2), '-3 pp');
  assert.equal(formatSignedPp(0), '0 pp');
  assert.equal(formatRunWpSummary({ startTeamWp: 12.2, endTeamWp: 47.6, deltaWp: 35.4 }), '12% → 48% (+35 pp)');
});

test('real NBA mirror archive runs are causal and exclude 0/1 closing pins', () => {
  const nbaDir = join(ROOT, 'nba', 'web', 'public', 'data', 'flow');
  if (!existsSync(nbaDir)) return;
  const file = readdirSync(nbaDir).find(isArchiveFileName);
  assert.ok(file, 'expected at least one NBA flow archive');
  const archive = JSON.parse(readFileSync(join(nbaDir, file), 'utf8'));
  const gameSec = (p) => (p.period <= 4 ? (p.period - 1) * 720 + (720 - p.clockSec) : 2880 + (p.period - 5) * 300 + (300 - p.clockSec));
  const points = flowPoints(archive.plays, gameSec);
  const runs = detectUnansweredRuns(archive.plays, { points });
  for (const r of runs) {
    assert.ok(r.points >= 10);
    if (r.startTeamWp != null) {
      const preIdx = Math.max(0, r.startIdx - 1);
      assert.equal(isPinnedWp(archive.plays[preIdx].homeWp), false, 'start play must not be pinned to 0 or 1');
      assert.ok(r.startTeamWp >= 0 && r.startTeamWp <= 100);
      assert.ok(r.endTeamWp >= 0 && r.endTeamWp <= 100);
      assert.ok(Number.isFinite(r.deltaWp));
    }
  }
  const mid = Math.floor(archive.plays.length / 2);
  assert.deepEqual(
    detectUnansweredRuns(archive.plays, { upToIndex: mid, points }),
    detectUnansweredRuns(archive.plays.slice(0, mid + 1), { points: points.slice(0, mid + 1) }),
  );
});

test('FlowChart.tsx and GameFlowReplay.tsx CSS use only --fo-* tokens and zero betting/banned terms', () => {
  for (const name of ['FlowChart.tsx', 'GameFlowReplay.tsx', 'runLabels.js']) {
    const src = readFileSync(join(FLOW_DIR, name), 'utf8');
    assert.deepEqual(findBetTermsInText(src), [], `${name} must contain zero betting terms`);
    assert.doesNotMatch(src, /\b(momentum|trend)\b/i, `${name} must not use "trend" or "momentum"`);
  }
  for (const name of ['FlowChart.tsx', 'GameFlowReplay.tsx']) {
    const src = readFileSync(join(FLOW_DIR, name), 'utf8');
    const cssMatch = src.match(/export const (?:FLOW_CHART_CSS|REPLAY_CSS) = `([\s\S]*?)`;/);
    assert.ok(cssMatch, `${name} exports CSS string`);
    const css = cssMatch[1];
    assert.doesNotMatch(css, /#[0-9a-fA-F]{3,8}\b/, `${name} CSS must not hardcode hex colors`);
    assert.doesNotMatch(css, /\brgba?\s*\(/i, `${name} CSS must not hardcode rgb/rgba colors`);
    assert.doesNotMatch(css, /\bhsla?\s*\(/i, `${name} CSS must not hardcode hsl/hsla colors`);
  }
});
