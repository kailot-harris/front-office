/**
 * ESPN live-feed adapter for the in-game companion (NBA_analytics#353, beta).
 *
 * The browser polls ESPN's public scoreboard and summary endpoints (CORS is
 * open; front-office#248). This adapter is a WHITELIST: it reads only the
 * fields listed below and builds new objects from them, so every other field
 * in ESPN's payload (including any pricing/market fields) is dropped before
 * anything is stored. A payload that fails the schema yields `ok: false`, and
 * the UI shows "live data unavailable" rather than a wrong number.
 */
import { z } from 'zod';
import type { GamePhase, LiveInjuryItem } from '@/lib/live/liveWp';

export const ESPN_DEFAULT_BASE = 'https://site.api.espn.com';
const NBA_PATH = '/apis/site/v2/sports/basketball/nba';

/** Feed base URL. Production uses ESPN; a local simulator can be set for development only. */
export function feedBase(): string {
  const override = process.env.NEXT_PUBLIC_NBA_LIVE_FEED_BASE;
  return override && override.length > 0 ? override.replace(/\/$/, '') : ESPN_DEFAULT_BASE;
}
export const scoreboardUrl = (base: string, yyyymmdd: string) => `${base}${NBA_PATH}/scoreboard?dates=${yyyymmdd}`;
export const summaryUrl = (base: string, eventId: string) => `${base}${NBA_PATH}/summary?event=${encodeURIComponent(eventId)}`;

// ---------- schemas (zod objects drop unknown keys) ----------
const TeamSchema = z.object({ id: z.string().min(1), abbreviation: z.string().min(1) });
const CompetitorSchema = z.object({
  homeAway: z.enum(['home', 'away']),
  score: z.string().optional(),
  team: TeamSchema,
});
const StatusSchema = z.object({
  clock: z.number().finite().nonnegative(),
  displayClock: z.string(),
  period: z.number().int().nonnegative(),
  type: z.object({
    name: z.string(),
    state: z.enum(['pre', 'in', 'post']),
    completed: z.boolean(),
    detail: z.string().optional(),
    shortDetail: z.string().optional(),
  }),
});
/**
 * ESPN's scoreboard `situation.lastPlay.text`: the one "what just happened" string the
 * scoreboard carries. Parsed on its own rather than inside EventSchema so a shape ESPN
 * changes here can never fail a whole event and blank out the score (#395).
 */
const SituationSchema = z.object({ lastPlay: z.object({ text: z.string() }) });

/** `situation.lastPlay.text` as a trimmed non-empty string, or null when ESPN has none. */
export function lastPlayText(situation: unknown): string | null {
  const parsed = SituationSchema.safeParse(situation);
  if (!parsed.success) return null;
  const text = parsed.data.lastPlay.text.trim();
  return text.length > 0 ? text : null;
}

const EventSchema = z.object({
  id: z.string().min(1),
  date: z.string().min(1),
  status: StatusSchema,
  competitions: z
    .array(z.object({ competitors: z.array(CompetitorSchema).length(2), situation: z.unknown().optional() }))
    .min(1),
});
const ScoreboardSchema = z.object({ events: z.array(z.unknown()) });

export interface LiveSide {
  espnId: string;
  abbr: string;
  score: number;
}
export interface LiveGame {
  eventId: string;
  startTime: string;
  state: GamePhase;
  statusName: string;
  detail: string;
  period: number;
  clockSec: number;
  displayClock: string;
  /** Halftime or a break between periods: the clock is not running. */
  inBreak: boolean;
  home: LiveSide;
  away: LiveSide;
  /** ESPN scoreboard `situation.lastPlay.text`, or null when absent. The only play-level
   *  signal the scoreboard carries; full play-by-play needs the summary endpoint. */
  lastPlay: string | null;
}
export type ParsedEvent = { ok: true; game: LiveGame } | { ok: false; eventId: string | null; error: string };

const BREAK_STATUSES = new Set(['STATUS_HALFTIME', 'STATUS_END_PERIOD']);

function parseScore(raw: string | undefined, state: GamePhase): number | null {
  if (raw == null || raw === '') return state === 'pre' ? 0 : null;
  const n = Number(raw);
  return Number.isInteger(n) && n >= 0 ? n : null;
}

export function adaptEvent(raw: unknown): ParsedEvent {
  const parsed = EventSchema.safeParse(raw);
  if (!parsed.success) {
    const id = typeof raw === 'object' && raw && typeof (raw as { id?: unknown }).id === 'string' ? (raw as { id: string }).id : null;
    return { ok: false, eventId: id, error: parsed.error.issues[0]?.message ?? 'schema' };
  }
  const e = parsed.data;
  const comps = e.competitions[0].competitors;
  const home = comps.find((c) => c.homeAway === 'home');
  const away = comps.find((c) => c.homeAway === 'away');
  if (!home || !away) return { ok: false, eventId: e.id, error: 'missing home or away competitor' };
  const state = e.status.type.state;
  const hs = parseScore(home.score, state);
  const as = parseScore(away.score, state);
  if (hs == null || as == null) return { ok: false, eventId: e.id, error: 'score is not a whole number' };
  if (state === 'in' && e.status.period < 1) return { ok: false, eventId: e.id, error: 'live game without a period' };
  return {
    ok: true,
    game: {
      eventId: e.id,
      startTime: e.date,
      state,
      statusName: e.status.type.name,
      detail: e.status.type.shortDetail ?? e.status.type.detail ?? '',
      period: e.status.period,
      clockSec: e.status.clock,
      displayClock: e.status.displayClock,
      inBreak: BREAK_STATUSES.has(e.status.type.name),
      home: { espnId: home.team.id, abbr: home.team.abbreviation, score: hs },
      away: { espnId: away.team.id, abbr: away.team.abbreviation, score: as },
      lastPlay: lastPlayText(e.competitions[0].situation),
    },
  };
}

export type ParsedScoreboard = { ok: true; events: ParsedEvent[] } | { ok: false; error: string };

export function adaptScoreboard(raw: unknown): ParsedScoreboard {
  const parsed = ScoreboardSchema.safeParse(raw);
  if (!parsed.success) return { ok: false, error: 'scoreboard has no events list' };
  return { ok: true, events: parsed.data.events.map(adaptEvent) };
}

// ---------- summary: play-by-play and the player box score ----------
const PlaySchema = z.object({
  sequenceNumber: z.string(),
  text: z.string().optional(),
  type: z.object({ text: z.string().optional() }).optional(),
  awayScore: z.number().int().nonnegative(),
  homeScore: z.number().int().nonnegative(),
  period: z.object({ number: z.number().int().positive() }),
  clock: z.object({ displayValue: z.string() }),
  scoringPlay: z.boolean().optional(),
  shootingPlay: z.boolean().optional(),
  scoreValue: z.number().int().nonnegative().optional(),
  team: z.object({ id: z.string() }).optional(),
  participants: z.array(z.object({ athlete: z.object({ id: z.string() }) })).optional(),
  wallclock: z.string().optional(),
});
const SummarySchema = z.object({ plays: z.array(z.unknown()) });

export interface LivePlay {
  /** ESPN sequenceNumber: a stable id for the play, in the order it was logged. Late-logged or corrected plays get
   *  a higher number than their place in the game, so never sort by it; use `order`. */
  seq: number;
  /** Position in ESPN's plays array, which is game-time order. Sort plays by this. */
  order: number;
  period: number;
  clockSec: number;
  homeScore: number;
  awayScore: number;
  text: string;
  scoring: boolean;
  /** ESPN shootingPlay: a field goal or free throw attempt (a blocked shot included). */
  shooting: boolean;
  /** Points on the play (0 when not scoring). */
  points: number;
  /** ESPN play type text, e.g. "Substitution", "Jump Shot". */
  type: string;
  /** ESPN team id the play is credited to, when given. */
  teamId: string | null;
  /** Athlete ids in ESPN order. For a substitution: [entering, leaving]. */
  athletes: string[];
  /** ESPN wallclock (real time the play was logged, ISO-8601), when given. Used by the game-flow archive. */
  wallclock?: string | null;
}

/** One player's line in the live box score (counting stats only, as ESPN reports them). */
export interface BoxPlayer {
  id: string;
  name: string;
  position: string;
  starter: boolean;
  dnp: boolean;
  min: number;
  pts: number;
  fgm: number;
  fga: number;
  tpm: number;
  tpa: number;
  ftm: number;
  fta: number;
  oreb: number;
  dreb: number;
  reb: number;
  ast: number;
  tov: number;
  stl: number;
  blk: number;
  pf: number;
  pm: number;
}
export interface BoxTeam {
  teamId: string;
  abbr: string;
  players: BoxPlayer[];
}
export interface LiveBox {
  teams: BoxTeam[];
}

/** ESPN box score column keys this adapter reads (by key, so a reordered column cannot shift a stat). */
const BOX_KEYS = {
  min: 'minutes',
  pts: 'points',
  fg: 'fieldGoalsMade-fieldGoalsAttempted',
  tp: 'threePointFieldGoalsMade-threePointFieldGoalsAttempted',
  ft: 'freeThrowsMade-freeThrowsAttempted',
  reb: 'rebounds',
  ast: 'assists',
  tov: 'turnovers',
  stl: 'steals',
  blk: 'blocks',
  oreb: 'offensiveRebounds',
  dreb: 'defensiveRebounds',
  pf: 'fouls',
  pm: 'plusMinus',
} as const;

const BoxAthleteSchema = z.object({
  athlete: z.object({
    id: z.string().min(1),
    displayName: z.string(),
    shortName: z.string().optional(),
    position: z.object({ abbreviation: z.string().optional() }).optional(),
  }),
  starter: z.boolean().optional(),
  didNotPlay: z.boolean().optional(),
  stats: z.array(z.string()),
});
const BoxTeamSchema = z.object({
  team: z.object({ id: z.string().min(1), abbreviation: z.string().min(1) }),
  statistics: z
    .array(z.object({ keys: z.array(z.string()), athletes: z.array(z.unknown()) }))
    .min(1),
});
const BoxSchema = z.object({ players: z.array(z.unknown()).length(2) });

/**
 * Cells ESPN leaves blank for a stat not yet counted. Mid-game it sends "-" for the minutes
 * of a player who has checked in but has no full minute yet (PHI-ATL 2026-12-04); before
 * this was accepted, that one cell hid the whole box score.
 */
const EMPTY_CELL = new Set(['', '-', '--']);
const int = (s: string | undefined): number | null => {
  if (s == null) return null;
  const t = s.trim();
  if (EMPTY_CELL.has(t)) return 0;
  const n = Number(t.replace(/^\+/, ''));
  return Number.isInteger(n) ? n : null;
};
const pair = (s: string | undefined): [number, number] | null => {
  if (s == null) return null;
  const m = /^(\d+)-(\d+)$/.exec(s.trim());
  if (m) return [Number(m[1]), Number(m[2])];
  return EMPTY_CELL.has(s.trim()) ? [0, 0] : null;
};

/** The player box score, or null when ESPN has none yet or it fails the schema (the plays still render). */
export function adaptBox(raw: unknown): LiveBox | null {
  const parsed = BoxSchema.safeParse(raw);
  if (!parsed.success) return null;
  const teams: BoxTeam[] = [];
  for (const rawTeam of parsed.data.players) {
    const t = BoxTeamSchema.safeParse(rawTeam);
    if (!t.success) return null;
    const { keys, athletes } = t.data.statistics[0];
    const col = Object.fromEntries(Object.entries(BOX_KEYS).map(([k, key]) => [k, keys.indexOf(key)])) as Record<keyof typeof BOX_KEYS, number>;
    if (Object.values(col).some((i) => i < 0)) return null;
    const players: BoxPlayer[] = [];
    for (const rawA of athletes) {
      const a = BoxAthleteSchema.safeParse(rawA);
      if (!a.success) return null;
      const st = a.data.stats;
      const base = {
        id: a.data.athlete.id,
        name: a.data.athlete.displayName,
        position: a.data.athlete.position?.abbreviation ?? '',
        starter: a.data.starter === true,
      };
      if (a.data.didNotPlay === true || st.length === 0) {
        players.push({ ...base, dnp: true, min: 0, pts: 0, fgm: 0, fga: 0, tpm: 0, tpa: 0, ftm: 0, fta: 0, oreb: 0, dreb: 0, reb: 0, ast: 0, tov: 0, stl: 0, blk: 0, pf: 0, pm: 0 });
        continue;
      }
      const fg = pair(st[col.fg]);
      const tp = pair(st[col.tp]);
      const ft = pair(st[col.ft]);
      const nums = { min: int(st[col.min]), pts: int(st[col.pts]), reb: int(st[col.reb]), ast: int(st[col.ast]), tov: int(st[col.tov]), stl: int(st[col.stl]), blk: int(st[col.blk]), oreb: int(st[col.oreb]), dreb: int(st[col.dreb]), pf: int(st[col.pf]), pm: int(st[col.pm]) };
      if (!fg || !tp || !ft || Object.values(nums).some((v) => v == null)) return null;
      const n = nums as Record<keyof typeof nums, number>;
      players.push({ ...base, dnp: false, ...n, fgm: fg[0], fga: fg[1], tpm: tp[0], tpa: tp[1], ftm: ft[0], fta: ft[1] });
    }
    teams.push({ teamId: t.data.team.id, abbr: t.data.team.abbreviation, players });
  }
  return { teams };
}

/** "5:32" -> 332, "12.3" -> 12.3, anything else -> null. */
export function parseClock(display: string): number | null {
  const s = display.trim();
  const mmss = /^(\d{1,2}):(\d{2})(?:\.\d+)?$/.exec(s);
  if (mmss) return Number(mmss[1]) * 60 + Number(mmss[2]);
  if (/^\d{1,2}(?:\.\d+)?$/.test(s)) return Number(s);
  return null;
}

const InjuryTeamBlockSchema = z.object({
  team: z.object({ id: z.string().min(1) }),
  injuries: z
    .array(
      z.object({
        status: z.string().min(1),
        athlete: z.object({
          id: z.string().min(1),
          displayName: z.string().min(1),
        }),
      }),
    )
    .optional(),
});

/** Whitelist ESPN summary injuries[] into LiveInjuryItem[] (drops all non-whitelisted fields). */
export function adaptInjuries(raw: unknown): LiveInjuryItem[] {
  if (!Array.isArray(raw)) return [];
  const out: LiveInjuryItem[] = [];
  for (const block of raw) {
    const parsed = InjuryTeamBlockSchema.safeParse(block);
    if (!parsed.success) continue;
    const teamId = parsed.data.team.id;
    for (const item of parsed.data.injuries ?? []) {
      out.push({
        athleteId: item.athlete.id,
        name: item.athlete.displayName,
        teamId,
        status: item.status,
      });
    }
  }
  return out;
}

export type ParsedSummary =
  | { ok: true; plays: LivePlay[]; skipped: number; box: LiveBox | null; injuries: LiveInjuryItem[] }
  | { ok: false; error: string };

/** Plays in game order (ESPN's feed order, not sequenceNumber) plus the box score and whitelisted injury statuses. Individual malformed plays are skipped and counted; a summary
 *  where most plays fail is treated as unavailable rather than drawn from a fraction of the game. */
export function adaptSummary(raw: unknown): ParsedSummary {
  const parsed = SummarySchema.safeParse(raw);
  if (!parsed.success) return { ok: false, error: 'summary has no plays list' };
  const plays: LivePlay[] = [];
  let skipped = 0;
  for (const [order, p] of parsed.data.plays.entries()) {
    const r = PlaySchema.safeParse(p);
    const clockSec = r.success ? parseClock(r.data.clock.displayValue) : null;
    const seq = r.success ? Number(r.data.sequenceNumber) : NaN;
    if (!r.success || clockSec == null || !Number.isFinite(seq)) {
      skipped += 1;
      continue;
    }
    const scoring = r.data.scoringPlay === true;
    plays.push({
      seq,
      order,
      period: r.data.period.number,
      clockSec,
      homeScore: r.data.homeScore,
      awayScore: r.data.awayScore,
      text: r.data.text ?? '',
      scoring,
      shooting: r.data.shootingPlay === true,
      points: scoring ? (r.data.scoreValue ?? 0) : 0,
      type: r.data.type?.text ?? '',
      teamId: r.data.team?.id ?? null,
      athletes: (r.data.participants ?? []).map((x) => x.athlete.id),
      wallclock: r.data.wallclock ?? null,
    });
  }
  const total = plays.length + skipped;
  if (total > 0 && skipped / total > 0.5) return { ok: false, error: `${skipped} of ${total} plays failed the schema` };
  plays.sort((a, b) => a.order - b.order);
  const box = adaptBox((raw as { boxscore?: unknown }).boxscore);
  const injuries = adaptInjuries((raw as { injuries?: unknown }).injuries);
  return { ok: true, plays, skipped, box, injuries };
}

/** ET calendar date(s) to ask the scoreboard for. Before 06:00 ET last night's games may still be on. */
export function scoreboardDates(now: Date): string[] {
  const fmt = (d: Date) => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York' }).format(d).replace(/-/g, '');
  const hour = Number(new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', hour: 'numeric', hourCycle: 'h23' }).format(now));
  const today = fmt(now);
  if (hour < 6) return [fmt(new Date(now.getTime() - 24 * 3600 * 1000)), today];
  return [today];
}

/** Refresh rate once a tracked game is in progress or past its scheduled start (owner, 2026-12-04). */
export const LIVE_POLL_MS = 2_000;
/** Refresh rate while every tracked game is still before its scheduled start. */
export const IDLE_POLL_MS = 60_000;
/** Retry delay after a failed request, so an ESPN error or rate limit is not hit every 2 s. */
export const ERROR_POLL_MS = 10_000;

/**
 * Next poll delay for the scoreboard, from the games being tracked (null = stop).
 * Games often tip several minutes after the scheduled time, so a game still "pre" past its
 * scheduled start is polled at the live rate to catch the tip within a couple of seconds.
 * Before that, the idle delay is shortened so the first fast poll lands on the scheduled start.
 */
export function scoreboardPollMs(
  games: readonly Pick<LiveGame, 'state' | 'inBreak' | 'startTime'>[],
  nowMs: number = Date.now(),
): number | null {
  if (games.length === 0) return IDLE_POLL_MS;
  if (games.some((g) => g.state === 'in')) return LIVE_POLL_MS;
  const starts = games.filter((g) => g.state === 'pre').map((g) => Date.parse(g.startTime));
  if (starts.length === 0) return null;
  if (starts.some((t) => !Number.isFinite(t) || t <= nowMs)) return LIVE_POLL_MS;
  return Math.max(LIVE_POLL_MS, Math.min(IDLE_POLL_MS, Math.min(...starts) - nowMs));
}
export const SUMMARY_POLL_MS = LIVE_POLL_MS;
