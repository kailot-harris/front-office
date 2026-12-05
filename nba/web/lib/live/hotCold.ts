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

/**
 * Season lines from player_leaders.json (season_totals is columnar), keyed by ESPN athlete
 * id. With `teams` (our team codes) only those teams are kept; without, every player.
 * Used on the server for the live companion and in the browser for past-game replays.
 */
export function seasonLinesFromLeaders(raw: unknown, teams: readonly string[] | null = null): Record<string, SeasonLine> {
  const cols = (raw as { season_totals?: { players?: Record<string, unknown[]> } } | null)?.season_totals?.players;
  const need = ['player_id', 'team', 'games', 'min', 'pts', 'fga', 'fta', 'fg3m', 'fg3a'] as const;
  if (!cols || need.some((k) => !Array.isArray(cols[k]))) return {};
  const keep = teams ? new Set(teams) : null;
  const num = (k: (typeof need)[number], i: number) => {
    const v = Number(cols[k][i]);
    return Number.isFinite(v) ? v : 0;
  };
  const out: Record<string, SeasonLine> = {};
  cols.player_id.forEach((id, i) => {
    if (keep && !keep.has(String(cols.team[i]))) return;
    out[String(id)] = { games: num('games', i), min: num('min', i), pts: num('pts', i), fga: num('fga', i), fta: num('fta', i), fg3m: num('fg3m', i), fg3a: num('fg3a', i) };
  });
  return out;
}
