/**
 * Explorer parity (NBA_analytics#304): the browser's raw splits
 * (lib/rotationSplits.ts) equal R's (tools/rotation_explorer_parity.R) on real
 * NYK and LAL 2025-26 combinations, for every stat and every figure (split,
 * comparison, difference, minutes, possessions, interval), within 1e-9. For
 * card-style pair splits the difference also equals rotation_raw() from
 * rotation_models.R, which is how a card's `raw` value reproduces.
 *
 * Fixtures: web/tests/fixtures/rotations/parity/ (a real subset of 15 games per
 * team, exported with export_rotation_stints(); test-only, never read by app
 * code). Regenerate with `Rscript tools/rotation_explorer_parity.R --build`.
 */
import { describe, expect, it } from 'vitest';
import { RotationStintsFileSchema } from '../contracts/schemas';
import { stintViolations } from '../contracts/rotationInvariants';
import { ROTATION_STAT_ORDER, computeSplit, prepareStints, type StatSplit } from '@/lib/rotationSplits';
import type { RotationStatKey, RotationStintsFile } from '@/lib/types';
import nykSubset from '../fixtures/rotations/parity/nyk_stints_subset.json';
import lalSubset from '../fixtures/rotations/parity/lal_stints_subset.json';
import expected from '../fixtures/rotations/parity/expected.json';

const TOL = 1e-9;

type Num = number | null | undefined;
interface ExpectedStat {
  split: Num;
  comparison: Num;
  difference: Num;
  se: Num;
  interval_low: Num;
  interval_high: Num;
  games_split: number;
  games_comparison: number;
}
interface ExpectedSplit {
  team: string;
  season: string;
  fixture: string;
  kind: string;
  on: string[];
  off: string[];
  split_minutes: number;
  split_possessions: number;
  comparison_minutes: number;
  comparison_possessions: number;
  split_stints: number;
  split_games: number;
  stats: Partial<Record<RotationStatKey, ExpectedStat>>;
  rotation_raw?: Partial<Record<RotationStatKey, Num>>;
}

const files: Record<string, RotationStintsFile> = {
  'nyk_stints_subset.json': nykSubset as RotationStintsFile,
  'lal_stints_subset.json': lalSubset as RotationStintsFile,
};
const prepared = Object.fromEntries(Object.entries(files).map(([k, f]) => [k, prepareStints(f)]));
const splits = (expected as { splits: ExpectedSplit[] }).splits;

let compared = 0;
let maxGap = 0;
function close(got: Num, want: Num, label: string) {
  compared += 1;
  const g = got ?? null;
  const w = want ?? null;
  if (g === null || w === null) {
    expect(g, label).toBe(w);
    return;
  }
  const gap = Math.abs(g - w);
  maxGap = Math.max(maxGap, gap);
  expect(gap, `${label}: browser ${g} vs R ${w}`).toBeLessThanOrEqual(TOL);
}

const FIELDS: [keyof StatSplit, keyof ExpectedStat][] = [
  ['split', 'split'],
  ['comparison', 'comparison'],
  ['difference', 'difference'],
  ['se', 'se'],
  ['intervalLow', 'interval_low'],
  ['intervalHigh', 'interval_high'],
  ['gamesSplit', 'games_split'],
  ['gamesComparison', 'games_comparison'],
];

describe('explorer parity with R on real NYK and LAL splits', () => {
  it('uses contract-valid real subsets with at least 6 splits per team, covering the required kinds', () => {
    for (const f of Object.values(files)) {
      expect(RotationStintsFileSchema.safeParse(f).success).toBe(true);
      expect(stintViolations(f)).toEqual([]);
      expect(f.season).toBe('2025-26');
      expect(f.games.length).toBe(15);
    }
    for (const team of ['NYK', 'LAL']) {
      const mine = splits.filter((s) => s.team === team);
      expect(mine.length).toBeGreaterThanOrEqual(6);
      expect(mine.some((s) => s.on.length === 2 && s.off.length === 0)).toBe(true);
      expect(mine.some((s) => s.on.length === 2 && s.off.length === 1)).toBe(true);
      expect(mine.some((s) => s.on.length === 1 && s.off.length === 0)).toBe(true);
    }
    expect(splits.some((s) => s.kind.startsWith('away-heavy'))).toBe(true);
  });

  for (const e of splits) {
    it(`${e.team} ${e.kind}: on [${e.on.join(', ')}] off [${e.off.join(', ')}]`, () => {
      const r = computeSplit(prepared[e.fixture], { on: e.on, off: e.off });
      close(r.splitMinutes, e.split_minutes, 'split minutes');
      close(r.splitPossessions, e.split_possessions, 'split possessions');
      close(r.comparisonMinutes, e.comparison_minutes, 'comparison minutes');
      close(r.comparisonPossessions, e.comparison_possessions, 'comparison possessions');
      close(r.splitStints, e.split_stints, 'split stints');
      close(r.splitGames, e.split_games, 'split games');
      for (const stat of ROTATION_STAT_ORDER) {
        const got = r.stats[stat];
        const want = e.stats[stat];
        expect(Boolean(got), `${stat} present`).toBe(Boolean(want));
        if (!got || !want) continue;
        for (const [g, w] of FIELDS) close(got[g] as Num, want[w], `${stat} ${String(g)}`);
      }
      if (e.on.length === 2 && e.off.length === 0) {
        expect(e.rotation_raw, 'card-style pair split carries rotation_raw').toBeTruthy();
        for (const stat of ROTATION_STAT_ORDER) {
          close(r.stats[stat]?.difference, e.rotation_raw?.[stat], `${stat} difference vs rotation_raw()`);
        }
      }
    });
  }

  it('compared every figure (summary)', () => {
    expect(compared).toBeGreaterThan(1000);
    expect(maxGap).toBeLessThanOrEqual(TOL);
    console.info(`explorer parity: ${splits.length} splits, ${compared} figures, max abs gap ${maxGap.toExponential(2)}`);
  });
});
