/**
 * Hot & cold vs. season (NFL_analytics#307 phase 2): whether a player's line in this
 * game is unusual for them, measured against what their season rate predicts for the
 * share of the game that has actually been played.
 *
 *   expected = (season scrimmage yards / games) * elapsed share of a full game
 *   hot   when the player has at least HOT_MIN_TOUCHES and yards - expected >= band
 *   cold  when the player has at least COLD_MIN_TOUCHES and expected - yards >= band
 *   band  = max(MARGIN_YARDS, MARGIN_SHARE * expected)
 *
 * The denominator is the deliberate difference from NBA's version. There, expected
 * points are the season rate times the minutes the player has been on the floor. NFL
 * box scores report no per-player playing time at all, so there is no minutes figure
 * to prorate by — which is why export_live_season_lines.R ships season totals plus a
 * `games` count and leaves the division to this module. The honest substitute is the
 * share of a full game that has elapsed: a player two drives into the first quarter is
 * compared with two drives' worth of their season average, not a whole game's.
 *
 * That substitute assumes the player is on the field for their usual share of their
 * team's plays. A back who is splitting carries differently tonight, or who left
 * injured, will read hot or cold for a reason that is about usage rather than
 * performance — hence the touch minimums, and hence `GAME_SHARE_FLOOR`, below which no
 * label is given at all because a handful of snaps cannot separate the two.
 *
 * Yards is the measure because it is the one number every offensive position produces.
 * Scrimmage yards sum passing, rushing and receiving, so a quarterback who runs and a
 * back who catches are each credited for the whole of what they did.
 */
import type { BoxTeam } from '@/lib/live/espnAdapter';
import { gameSecondsAt, periodStartGameSec, REGULATION_GAME_SEC, REGULATION_PERIODS } from '@/lib/live/liveClock';

/** Touches (pass attempts + carries + targets) before a player can read hot. */
export const HOT_MIN_TOUCHES = 4;
/** Cold needs more evidence than hot: absence of production is the weaker signal. */
export const COLD_MIN_TOUCHES = 8;
/** Yardage band floor, so a small expected figure cannot be beaten by a single catch. */
export const MARGIN_YARDS = 25;
/** The band is also at least this share of expected, so big expectations need big misses. */
export const MARGIN_SHARE = 0.35;
/** Below this share of a full game, no label: too few snaps to tell usage from form. */
export const GAME_SHARE_FLOOR = 0.15;

/** One player's season totals, as live_season_lines.json carries them. */
export interface SeasonLine {
  games: number;
  name: string;
  position: string;
  team: string;
  passAttempts: number;
  passingYards: number;
  passingTds: number;
  carries: number;
  rushingYards: number;
  rushingTds: number;
  targets: number;
  receptions: number;
  receivingYards: number;
  receivingTds: number;
  /** nflverse GSIS id, when the export carries it: the player panel's id (front-office#285). */
  gsisId?: string;
}

/** Scrimmage yards: the one measure every offensive position contributes to. */
export const scrimmageYards = (s: { passingYards: number; rushingYards: number; receivingYards: number }) =>
  s.passingYards + s.rushingYards + s.receivingYards;

/** Touches: the volume figure the minimums are applied to. */
export const touches = (s: { passAttempts: number; carries: number; targets: number }) =>
  s.passAttempts + s.carries + s.targets;

/** What one player did in this game, read out of the box score. */
export interface GameLine {
  id: string;
  name: string;
  passAttempts: number;
  completions: number;
  passingYards: number;
  passingTds: number;
  carries: number;
  rushingYards: number;
  rushingTds: number;
  targets: number;
  receptions: number;
  receivingYards: number;
  receivingTds: number;
}

export type HotColdStatus = 'hot' | 'cold' | 'normal' | 'no_data' | 'too_early';

export interface HotColdRow {
  id: string;
  name: string;
  /** Position from the season line; '' when the player has none. */
  position: string;
  touches: number;
  yards: number;
  tds: number;
  expected: number | null;
  delta: number | null;
  status: HotColdStatus;
  /** Yards per touch in this game, or null with no touches. */
  perTouch: number | null;
  /** Yards per touch across the season, or null without a season line. */
  perTouchSeason: number | null;
  /** The player's season scrimmage yards per game, the figure `expected` is prorated from. */
  seasonPerGame: number | null;
}

/**
 * The share of a full game that has been played, as a fraction in (0, 1].
 *
 * `clockSec` counts down within the period, so elapsed is the period's start plus how
 * much of it has gone. Overtime is clamped to 1: a game past regulation has had a full
 * game's worth of offense, and letting the share exceed 1 would inflate every
 * expectation in the fifth quarter.
 */
export function gameShare(period: number, clockSec: number, final = false): number {
  if (final) return 1;
  if (!Number.isFinite(period) || period < 1) return 0;
  if (period > REGULATION_PERIODS) return 1;
  const elapsed = gameSecondsAt(period, Math.max(0, clockSec));
  // gameSecondsAt floors at the period start, so a bad clock cannot read as negative.
  return Math.min(1, Math.max(periodStartGameSec(period), elapsed) / REGULATION_GAME_SEC);
}

export function hotColdStatus(playerTouches: number, yards: number, expected: number): Exclude<HotColdStatus, 'no_data' | 'too_early'> {
  const band = Math.max(MARGIN_YARDS, MARGIN_SHARE * expected);
  const delta = yards - expected;
  if (playerTouches >= HOT_MIN_TOUCHES && delta >= band) return 'hot';
  if (playerTouches >= COLD_MIN_TOUCHES && -delta >= band) return 'cold';
  return 'normal';
}

/**
 * One row per player who touched the ball in this game, most above expectation first.
 * `share` is this game's elapsed share from `gameShare`; players with no season line
 * are kept, unlabelled, so the reader can see they were left out rather than wonder.
 */
export function hotCold(lines: readonly GameLine[], season: Readonly<Record<string, SeasonLine>>, share: number): HotColdRow[] {
  return lines
    .filter((l) => touches(l) > 0 || scrimmageYards(l) !== 0)
    .map((l) => {
      const s = season[l.id];
      const t = touches(l);
      const yards = scrimmageYards(l);
      const tds = l.passingTds + l.rushingTds + l.receivingTds;
      const perTouch = t > 0 ? yards / t : null;
      const base = { id: l.id, name: l.name, touches: t, yards, tds, perTouch };
      if (!s || s.games <= 0) {
        return { ...base, position: '', expected: null, delta: null, status: 'no_data' as const, perTouchSeason: null, seasonPerGame: null };
      }
      const seasonTouches = touches(s);
      const seasonPerGame = scrimmageYards(s) / s.games;
      const rest = {
        position: s.position,
        perTouchSeason: seasonTouches > 0 ? scrimmageYards(s) / seasonTouches : null,
        seasonPerGame,
      };
      if (share < GAME_SHARE_FLOOR) {
        return { ...base, ...rest, expected: null, delta: null, status: 'too_early' as const };
      }
      const expected = seasonPerGame * share;
      return { ...base, ...rest, expected, delta: yards - expected, status: hotColdStatus(t, yards, expected) };
    })
    .sort((a, b) => (b.delta ?? -Infinity) - (a.delta ?? -Infinity));
}

// ------------------------------------------------------------------------------------
// Reading the two inputs
// ------------------------------------------------------------------------------------

/** "28/43" -> [28, 43]; "--" and anything unparseable -> [0, 0]. */
function completionAttempts(display: string): [number, number] {
  const m = /^(-?\d+)\s*\/\s*(-?\d+)$/.exec(display.trim());
  if (!m) return [0, 0];
  return [Number(m[1]), Number(m[2])];
}

/** ESPN writes "--" for a blank cell and "1,003" for four figures. */
function num(display: string | undefined): number {
  if (display == null) return 0;
  const v = Number(display.trim().replace(/,/g, ''));
  return Number.isFinite(v) ? v : 0;
}

/** Column index by label, or -1. ESPN's labels are stable but its column order is not. */
const col = (columns: readonly string[], label: string) => columns.indexOf(label);

/**
 * This game's offensive lines for one box-score team, merged across the passing,
 * rushing and receiving categories: a quarterback who ran appears once, with both.
 * Defense, kicking, punting and returns are ignored — #307 asks about the ball
 * carriers, and the season export ships no season line for the rest.
 */
export function gameLinesFromBox(team: BoxTeam): GameLine[] {
  const byId = new Map<string, GameLine>();
  const row = (id: string, name: string): GameLine => {
    const found = byId.get(id);
    if (found) return found;
    const fresh: GameLine = {
      id,
      name,
      passAttempts: 0, completions: 0, passingYards: 0, passingTds: 0,
      carries: 0, rushingYards: 0, rushingTds: 0,
      targets: 0, receptions: 0, receivingYards: 0, receivingTds: 0,
    };
    byId.set(id, fresh);
    return fresh;
  };
  for (const cat of team.categories) {
    if (cat.name !== 'passing' && cat.name !== 'rushing' && cat.name !== 'receiving') continue;
    const yds = col(cat.columns, 'YDS');
    const td = col(cat.columns, 'TD');
    for (const r of cat.rows) {
      const line = row(r.id, r.name);
      if (cat.name === 'passing') {
        const ca = col(cat.columns, 'C/ATT');
        if (ca >= 0) [line.completions, line.passAttempts] = completionAttempts(r.stats[ca] ?? '');
        if (yds >= 0) line.passingYards = num(r.stats[yds]);
        if (td >= 0) line.passingTds = num(r.stats[td]);
      } else if (cat.name === 'rushing') {
        const car = col(cat.columns, 'CAR');
        if (car >= 0) line.carries = num(r.stats[car]);
        if (yds >= 0) line.rushingYards = num(r.stats[yds]);
        if (td >= 0) line.rushingTds = num(r.stats[td]);
      } else {
        const rec = col(cat.columns, 'REC');
        const tgts = col(cat.columns, 'TGTS');
        if (rec >= 0) line.receptions = num(r.stats[rec]);
        if (tgts >= 0) line.targets = num(r.stats[tgts]);
        if (yds >= 0) line.receivingYards = num(r.stats[yds]);
        if (td >= 0) line.receivingTds = num(r.stats[td]);
      }
    }
  }
  return [...byId.values()];
}

/** The columnar block live_season_lines.json carries, keyed by ESPN athlete id. */
const SEASON_COLUMNS = [
  'espn_athlete_id', 'name', 'position', 'team', 'games',
  'completions', 'pass_attempts', 'passing_yards', 'passing_tds',
  'carries', 'rushing_yards', 'rushing_tds',
  'targets', 'receptions', 'receiving_yards', 'receiving_tds',
] as const;

/**
 * Season lines from live_season_lines.json (the players block is columnar), keyed by
 * ESPN athlete id. An unreadable or wrong-shaped file gives {}, which shows every
 * player as having no season data rather than failing the tab.
 *
 * Deliberately not filtered by team. The export carries nflverse team codes (LA, WAS)
 * while the box score carries ESPN's (LAR, WSH), so a team filter here would drop real
 * players for a reason that has nothing to do with the data; the ESPN athlete id is
 * the only key either side agrees on, and it is already unique league-wide. The file is
 * read on the server, so carrying all of it costs the reader nothing.
 */
export function seasonLinesFromExport(raw: unknown): Record<string, SeasonLine> {
  const cols = (raw as { players?: Record<string, unknown[]> } | null)?.players;
  if (!cols || SEASON_COLUMNS.some((k) => !Array.isArray(cols[k]))) return {};
  const n = (k: (typeof SEASON_COLUMNS)[number], i: number) => {
    const v = Number((cols[k] as unknown[])[i]);
    return Number.isFinite(v) ? v : 0;
  };
  const s = (k: (typeof SEASON_COLUMNS)[number], i: number) => String((cols[k] as unknown[])[i] ?? '');
  const out: Record<string, SeasonLine> = {};
  const gsis = Array.isArray(cols.gsis_id) ? cols.gsis_id : null;
  (cols.espn_athlete_id as unknown[]).forEach((id, i) => {
    const gsisId = gsis && gsis[i] ? String(gsis[i]) : null;
    out[String(id)] = {
      ...(gsisId ? { gsisId } : {}),
      games: n('games', i),
      name: s('name', i),
      position: s('position', i),
      team: s('team', i),
      passAttempts: n('pass_attempts', i),
      passingYards: n('passing_yards', i),
      passingTds: n('passing_tds', i),
      carries: n('carries', i),
      rushingYards: n('rushing_yards', i),
      rushingTds: n('rushing_tds', i),
      targets: n('targets', i),
      receptions: n('receptions', i),
      receivingYards: n('receiving_yards', i),
      receivingTds: n('receiving_tds', i),
    };
  });
  return out;
}
