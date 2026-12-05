import { describe, expect, it } from 'vitest';
import { archiveViews } from '@/lib/flow/nbaArchiveViews';
import { buildNbaArchive } from '@/lib/flow/nbaArchive';
import { toLivePlays } from '@/lib/flow/nbaReplay';
import { adaptBox } from '@/lib/live/espnAdapter';
import { keyMoments, SWING_COUNT } from '@/lib/live/keyMoments';
import { seasonLinesFromLeaders } from '@/lib/live/hotCold';
import { GENERATED_AT, archiveOf, loadSummary } from './fixtures';

const FIXTURES = ['summary_401909088.json', 'summary_401909299_ot.json'] as const;
const WP = { margin: -2.5, sigma: 12, possession: { pointsPerPossession: 1.1, offensiveReboundRate: 0.3 } };

describe('archiveViews', () => {
  it('infers the starters and minutes of the ESPN box score; +/- within one point', () => {
    for (const f of FIXTURES) {
      const v = archiveViews(archiveOf(f));
      const box = adaptBox((loadSummary(f) as { boxscore: unknown }).boxscore)!;
      expect(v.teams.map((t) => t.teamId)).toEqual(box.teams.map((t) => t.teamId));
      for (const t of v.teams) {
        const bt = box.teams.find((x) => x.teamId === t.teamId)!;
        expect(t.players.filter((p) => p.starter)).toHaveLength(5);
        for (const p of t.players) {
          const b = bt.players.find((x) => x.id === p.id)!;
          expect([f, p.name, p.starter]).toEqual([f, p.name, b.starter]);
          expect(Math.abs(p.min - b.min), `${f} ${p.name} min`).toBeLessThanOrEqual(1);
          expect(Math.abs(p.pm - b.pm), `${f} ${p.name} +/-`).toBeLessThanOrEqual(1);
        }
        // Starters first, then by minutes.
        const firstBench = t.players.findIndex((p) => !p.starter);
        expect(t.players.slice(0, firstBench).every((p) => p.starter)).toBe(true);
      }
    }
  });

  it('ends at the final buzzer, overtime included', () => {
    expect(archiveViews(archiveOf('summary_401909088.json'))).toMatchObject({ endSec: 2880, lastPeriod: 4 });
    expect(archiveViews(archiveOf('summary_401909299_ot.json'))).toMatchObject({ endSec: 3180, lastPeriod: 5 });
  });

  it('key moments from the stored win probability match the live computation', () => {
    for (const f of FIXTURES) {
      const built = buildNbaArchive(loadSummary(f), GENERATED_AT, WP);
      if (!built.ok) throw new Error(built.error);
      const a = built.archive;
      const v = archiveViews(a);
      const live = keyMoments(toLivePlays(a), WP.margin, WP.sigma, SWING_COUNT, { params: WP.possession, homeId: a.home.id, awayId: a.away.id });
      expect(v.hasWp).toBe(true);
      expect(v.moments.swings.length).toBeGreaterThan(0);
      expect(v.moments).toEqual(live);
    }
  });

  it('uses the stored values, not a recomputation', () => {
    const built = buildNbaArchive(loadSummary('summary_401909088.json'), GENERATED_AT, WP);
    if (!built.ok) throw new Error(built.error);
    const a = structuredClone(built.archive);
    const jump = 40;
    a.plays.forEach((p, i) => (p.homeWp = i < jump ? 0.5 : 0.95));
    const top = archiveViews(a).moments.swings[0];
    expect(top.delta).toBeCloseTo(0.45, 5);
  });

  it('without win-probability inputs: score-based moments only, no swings or defensive plays', () => {
    const v = archiveViews(archiveOf('summary_401909088.json'));
    expect(v.hasWp).toBe(false);
    expect(v.moments.swings).toEqual([]);
    expect(v.moments.defensive).toEqual([]);
    expect(v.moments.leadChanges + v.moments.ties).toBeGreaterThan(0);
    expect(v.moments.biggestRun).not.toBeNull();
  });
});

describe('seasonLinesFromLeaders', () => {
  const raw = {
    season_totals: {
      players: {
        player_id: [1, 2],
        team: ['BOS', 'DET'],
        games: [10, 5],
        min: [300, 100],
        pts: [200, 50],
        fga: [150, 40],
        fta: [30, 10],
        fg3m: [20, 'x'],
        fg3a: [60, 15],
      },
    },
  };
  it('keeps every player by default and filters by team when asked', () => {
    expect(Object.keys(seasonLinesFromLeaders(raw))).toEqual(['1', '2']);
    expect(seasonLinesFromLeaders(raw, ['DET'])).toEqual({ '2': { games: 5, min: 100, pts: 50, fga: 40, fta: 10, fg3m: 0, fg3a: 15 } });
  });
  it('returns nothing for a malformed file', () => {
    expect(seasonLinesFromLeaders(null)).toEqual({});
    expect(seasonLinesFromLeaders({ season_totals: { players: { player_id: [1] } } })).toEqual({});
  });
});
