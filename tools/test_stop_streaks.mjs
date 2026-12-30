// Stop streaks (shared-ui/live/flow/stopStreaks.js) on real tracked archives, one per
// basketball league, with the counts read play by play. The hand-built cases are in
// shared-ui/_test/stopStreaks.test.ts. Run: node --test tools/test_stop_streaks.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { detectUnansweredRuns } from '../shared-ui/live/flow/runLabels.js';
import { detectStopStreaks, formatStopBreakdown, runAndStopEntries, splitPossessions } from '../shared-ui/live/flow/stopStreaks.js';
import { findBetTermsInText } from '../scripts/predeploy_gate.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const archive = (sport, id) => JSON.parse(readFileSync(join(ROOT, sport, 'web', 'public', 'data', 'flow', `${id}.json`), 'utf8'));

const LONGEST = [
  { sport: 'nba', id: '401909843', team: 'away', stops: 15, from: 209, to: 282, kinds: [6, 9, 0], forced: 7, points: 16 },
  { sport: 'wnba', id: '401857014', team: 'away', stops: 16, from: 5, to: 89, kinds: [9, 7, 0], forced: 5, points: 17 },
];

for (const want of LONGEST) {
  const { plays } = archive(want.sport, want.id);

  test(`${want.sport} ${want.id}: the longest streak matches the play-by-play reading`, () => {
    const s = detectStopStreaks(plays).reduce((a, b) => (b.stops > a.stops ? b : a));
    assert.deepEqual(
      { team: s.team, stops: s.stops, from: s.startIdx, to: s.endIdx, kinds: Object.values(s.kinds), forced: s.forced, points: s.points },
      { team: want.team, stops: want.stops, from: want.from, to: want.to, kinds: want.kinds, forced: want.forced, points: want.points },
    );
  });

  test(`${want.sport} ${want.id}: a cutoff gives the same streaks as a shorter game`, () => {
    for (let i = 0; i < plays.length; i += 7) {
      assert.deepEqual(detectStopStreaks(plays, { upToIndex: i }), detectStopStreaks(plays.slice(0, i + 1)));
    }
  });

  test(`${want.sport} ${want.id}: kinds add up, every listed streak appears once, no betting terms`, () => {
    const streaks = detectStopStreaks(plays);
    assert.ok(streaks.length > 0);
    for (const s of streaks) {
      assert.equal(Object.values(s.kinds).reduce((a, b) => a + b, 0), s.stops);
      assert.deepEqual(findBetTermsInText(`${s.stops} straight stops: ${formatStopBreakdown(s)}`), []);
    }
    const listed = runAndStopEntries(detectUnansweredRuns(plays), streaks).map((e) => (e.kind === 'run' ? e.stops : e.streak));
    assert.equal(new Set(listed.filter(Boolean)).size, streaks.length);
  });
}

test('football and baseball archives have no possessions or streaks', () => {
  const { plays } = JSON.parse(readFileSync(join(ROOT, 'shared-ui', 'live', 'flow', '_fixtures', 'mlb_flow_824056.json'), 'utf8'));
  for (const list of [plays, plays.map(({ mlb, ...p }) => ({ ...p, nfl: {} }))]) {
    assert.deepEqual(splitPossessions(list), []);
    assert.deepEqual(detectStopStreaks(list), []);
  }
});
