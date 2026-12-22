// Inputs for the producer tests in tools/test_play_text.mjs (kailot-harris/NBA_analytics#590).
// The NFL game is invented: every name, team, value and "provider" sentence here is made up.
// The MLB game is the shared fixture shared-ui/live/flow/_fixtures/mlb_flow_824056.json, read
// as rows; its sentences are only used in memory and never printed.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '../../..');

/** A toy model and adapter: enough for assembleArchive (homeWp from the score margin). */
export const toyModel = (version = 'toy-1') => ({ sport: 'x', version, homeWp: (x) => 1 / (1 + Math.exp(-x / 5)) });
export const toyAdapter = (sport, extra = {}) => ({ sport, modelInputs: (g) => g.plays.map((p) => p.homeScore - p.awayScore), ...extra });

const team = (id, abbr, name) => ({ id, abbr, name, score: 0 });
const who = (participants) => participants.map(([name, role, side = 'home'], i) => ({ athleteId: String(i + 1), role, name, side }));
const nfl = (period, h, a, type, participants, extra = {}, blk = {}) => ({
  period, clockSec: 600, wallclock: null, homeScore: h, awayScore: a, side: 'home', type, scoring: false, athleteIds: [], ...extra,
  nfl: { down: 1, distance: 10, ballOn: 'HOM 25', yards: 0, penalty: false, participants: who(participants), ...blk },
});

/** An invented NFL game as adapter rows (no order, no homeWp), with no `text` on any row. */
export function nflRows() {
  return {
    gameId: 'inv-1', season: 2026, date: '2026-10-04', generatedAt: '2026-10-05T04:00:00.000Z',
    home: { ...team('1', 'HOM', 'Harbor Herons'), score: 7 }, away: { ...team('2', 'AWY', 'Valley Vipers'), score: 0 },
    plays: [
      nfl(1, 0, 0, 'Kickoff', [['Pete Kick', 'kicker'], ['Ray Back', 'returner', 'away']], {}, { kickYards: 65, kickResult: 'touchback' }),
      nfl(1, 0, 0, 'Rush', [['Dax Run', 'rusher', 'away']], { side: 'away' }, { yards: 4, runGap: 'left_tackle' }),
      nfl(2, 0, 0, 'Pass Reception', [['Quinn Arc', 'passer'], ['Rex Lane', 'receiver']], {}, { yards: 12, passDepth: 'short', passSide: 'right' }),
      nfl(2, 7, 0, 'Passing Touchdown', [['Quinn Arc', 'passer'], ['Rex Lane', 'receiver'], ['Rex Lane', 'scorer'], ['Pete Kick', 'patScorer']], { scoring: true }, { yards: 21, passDepth: 'deep', passSide: 'left' }),
    ],
  };
}

/** Invented "provider" sentences for the NFL game: different words from the site's. */
export const NFL_PROVIDER = [
  'Opening boot sailed deep, no runback attempted.',
  'Ground attempt off the tackle box picked up a handful.',
  'Quick toss to the flat moved the chains.',
  'Strike over the top for six, conversion good.',
];

/** The shared MLB fixture as adapter rows plus its sentences, and its wpInputs. */
export function mlbFixture() {
  const a = JSON.parse(readFileSync(join(ROOT, 'shared-ui/live/flow/_fixtures/mlb_flow_824056.json'), 'utf8'));
  const rows = { gameId: a.gameId, season: a.season, date: a.date, generatedAt: a.generatedAt, home: a.home, away: a.away, plays: a.plays.map(({ order, homeWp, ...r }) => r) };
  return { rows, wpInputs: a.wpInputs, modelVersion: a.modelVersion };
}

/** The switch-off cases whose output must not change: [label, rows, wpInputs, modelVersion]. */
export function offCases() {
  const m = mlbFixture();
  const n = nflRows();
  const nWithText = { ...n, plays: n.plays.map((p, i) => ({ ...p, text: NFL_PROVIDER[i] })) };
  return [
    ['mlb fixture, with wpInputs', m.rows, m.wpInputs, m.modelVersion],
    ['mlb fixture, no wpInputs', m.rows, null, m.modelVersion],
    ['invented nfl, text set, margin inputs', nWithText, { margin: 3, sigma: 13 }, 'toy-1'],
    ['invented nfl, no text, no wpInputs', n, null, 'toy-1'],
  ];
}
