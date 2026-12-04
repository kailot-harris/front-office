/**
 * Hot & cold vs. season: tonight's scoring against what the player's season
 * scoring rate predicts for the minutes they have played so far.
 *
 *   expected so far = season PTS per minute * tonight's minutes
 *   hot   when MIN >= HOT_MIN_MINUTES  and PTS - expected >= max(MARGIN_PTS, MARGIN_SHARE * expected)
 *   cold  when MIN >= COLD_MIN_MINUTES and expected - PTS >= max(MARGIN_PTS, MARGIN_SHARE * expected)
 *
 * Shooting (TS%, 3P%) is shown next to the season rate for context; it does not
 * decide the label. Players with no season record show "no season data".
 */
import type { BoxPlayer } from '@/lib/live/espnAdapter';
import { trueShooting } from '@/lib/live/boxStats';

export const HOT_MIN_MINUTES = 8;
export const COLD_MIN_MINUTES = 12;
export const MARGIN_PTS = 4;
export const MARGIN_SHARE = 0.35;

/** Season totals for one player, keyed elsewhere by ESPN athlete id. */
export interface SeasonLine {
  games: number;
  min: number;
  pts: number;
  fga: number;
  fta: number;
  fg3m: number;
  fg3a: number;
}

export type HotColdStatus = 'hot' | 'cold' | 'normal' | 'no_data';

export interface HotColdRow {
  id: string;
  name: string;
  min: number;
  pts: number;
  expected: number | null;
  delta: number | null;
  status: HotColdStatus;
  tsTonight: number | null;
  tsSeason: number | null;
  tpTonight: number | null;
  tpSeason: number | null;
  tpa: number;
}

export function hotColdStatus(min: number, pts: number, expected: number): Exclude<HotColdStatus, 'no_data'> {
  const band = Math.max(MARGIN_PTS, MARGIN_SHARE * expected);
  const delta = pts - expected;
  if (min >= HOT_MIN_MINUTES && delta >= band) return 'hot';
  if (min >= COLD_MIN_MINUTES && -delta >= band) return 'cold';
  return 'normal';
}

export function hotCold(players: readonly BoxPlayer[], season: Readonly<Record<string, SeasonLine>>): HotColdRow[] {
  return players
    .filter((p) => !p.dnp && p.min > 0)
    .map((p) => {
      const s = season[p.id];
      const tpTonight = p.tpa > 0 ? p.tpm / p.tpa : null;
      if (!s || s.min <= 0) {
        return { id: p.id, name: p.name, min: p.min, pts: p.pts, expected: null, delta: null, status: 'no_data' as const, tsTonight: trueShooting(p), tsSeason: null, tpTonight, tpSeason: null, tpa: p.tpa };
      }
      const expected = (s.pts / s.min) * p.min;
      return {
        id: p.id,
        name: p.name,
        min: p.min,
        pts: p.pts,
        expected,
        delta: p.pts - expected,
        status: hotColdStatus(p.min, p.pts, expected),
        tsTonight: trueShooting(p),
        tsSeason: trueShooting(s),
        tpTonight,
        tpSeason: s.fg3a > 0 ? s.fg3m / s.fg3a : null,
        tpa: p.tpa,
      };
    })
    .sort((a, b) => (b.delta ?? -Infinity) - (a.delta ?? -Infinity));
}
