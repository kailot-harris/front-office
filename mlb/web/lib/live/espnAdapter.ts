/**
 * Minimal ESPN MLB scoreboard adapter for the live cards (front-office#351).
 *
 * Modelled on WNBA_analytics lib/live/espnAdapter.ts, with baseball's game state instead of a
 * clock: inning, half, outs, baserunners and the last play. It is a WHITELIST: it reads only the
 * fields listed below and builds new objects from them, so every other field in ESPN's payload
 * (including any pricing or market fields) is dropped before anything is stored. A payload that
 * fails the schema yields `ok: false`, and the UI shows the published data rather than a wrong
 * number.
 *
 * Fields read, per event:
 *   id, date
 *   status.period (inning), status.type.{name, state, completed, description, detail, shortDetail}
 *   competitions[0].competitors[].{homeAway, score, team.{id, abbreviation}}
 *   competitions[0].situation.{outs, onFirst, onSecond, onThird, lastPlay.text} (live games only)
 *
 * MLB's committed data is keyed by MLB Stats API game_pk, not ESPN event id, so a live game is
 * matched to a committed one by date and teams (see matchLiveGames in cardState.ts).
 *
 * Only components/live/useLiveScoreboard.ts may build these URLs; it polls them through the
 * shared request budget (components/fo-shared/liveBudget.js, front-office#350).
 */
import { z } from 'zod';

export const ESPN_DEFAULT_BASE = 'https://site.api.espn.com';
const MLB_PATH = '/apis/site/v2/sports/baseball/mlb';

/** Feed base URL. Production uses ESPN; a local simulator can be set for development only. */
export function feedBase(): string {
  const override = process.env.NEXT_PUBLIC_MLB_LIVE_FEED_BASE;
  return override && override.length > 0 ? override.replace(/\/$/, '') : ESPN_DEFAULT_BASE;
}
export const scoreboardUrl = (base: string, yyyymmdd: string) => `${base}${MLB_PATH}/scoreboard?dates=${yyyymmdd}`;

/**
 * ESPN abbreviations that differ from the site's canonical codes (lib/teams.ts). ESPN has used
 * OAK and ATH for the Athletics; the rest are common alternates, mapped so a feed change does
 * not silently drop a game.
 */
const ESPN_ABBR_ALIASES: Record<string, string> = {
  OAK: 'ATH',
  AZ: 'ARI',
  CWS: 'CHW',
  WAS: 'WSH',
  KCR: 'KC',
  SDP: 'SD',
  SFG: 'SF',
  TBR: 'TB',
};
export function canonicalAbbr(espnAbbr: string): string {
  const up = espnAbbr.trim().toUpperCase();
  return ESPN_ABBR_ALIASES[up] ?? up;
}

// ---------- schemas (zod objects drop unknown keys) ----------
const CompetitorSchema = z.object({
  homeAway: z.enum(['home', 'away']),
  score: z.string().optional(),
  team: z.object({ id: z.string().min(1), abbreviation: z.string().min(1) }),
});
const SituationSchema = z
  .object({
    outs: z.number().int().min(0).max(3).optional(),
    onFirst: z.boolean().optional(),
    onSecond: z.boolean().optional(),
    onThird: z.boolean().optional(),
    lastPlay: z.object({ text: z.string().optional() }).optional(),
  })
  .optional();
const StatusSchema = z.object({
  period: z.number().int().nonnegative(),
  type: z.object({
    name: z.string(),
    state: z.enum(['pre', 'in', 'post']),
    completed: z.boolean(),
    description: z.string().optional(),
    detail: z.string().optional(),
    shortDetail: z.string().optional(),
  }),
});
const EventSchema = z.object({
  id: z.string().min(1),
  date: z.string().min(1),
  status: StatusSchema,
  competitions: z
    .array(z.object({ competitors: z.array(CompetitorSchema).length(2), situation: SituationSchema }))
    .min(1),
});
const ScoreboardSchema = z.object({ events: z.array(z.unknown()) });

export type GamePhase = 'pre' | 'in' | 'post';
/** Which half of the inning: ESPN shows Top, Bot, Mid and End in its status line. */
export type InningHalf = 'top' | 'bottom' | 'middle' | 'end';

export interface LiveSide {
  espnId: string;
  /** The site's canonical code (lib/teams.ts), after ESPN alias mapping. */
  abbr: string;
  score: number;
}
export interface Bases {
  first: boolean;
  second: boolean;
  third: boolean;
}
export interface LiveGame {
  eventId: string;
  startTime: string;
  state: GamePhase;
  /** ESPN's status.type.completed: only a completed 'post' game is a final. */
  completed: boolean;
  statusName: string;
  /** ESPN's status description, e.g. "In Progress", "Rain Delay", "Final". */
  statusDescription: string;
  /** ESPN's short status line, e.g. "Top 5th" or "Final/10". */
  detail: string;
  /** Inning number (ESPN status.period); 0 before the first pitch. */
  inning: number;
  half: InningHalf | null;
  /** Outs in the current half inning, when ESPN gives them for a live game. */
  outs: number | null;
  /** Runners on base, when ESPN gives them for a live game. */
  bases: Bases | null;
  /** ESPN's text for the last play, when it gives one. */
  lastPlay: string | null;
  home: LiveSide;
  away: LiveSide;
}
export type ParsedEvent = { ok: true; game: LiveGame } | { ok: false; eventId: string | null; error: string };

const HALF_PATTERNS: Array<[RegExp, InningHalf]> = [
  [/^top\b/i, 'top'],
  [/^bot(tom)?\b/i, 'bottom'],
  [/^mid(dle)?\b/i, 'middle'],
  [/^end\b/i, 'end'],
];

/** The half of the inning from ESPN's status line ("Top 5th", "Bot 9th", "Mid 3rd", "End 7th"). */
export function parseHalf(detail: string | undefined): InningHalf | null {
  if (!detail) return null;
  for (const [re, half] of HALF_PATTERNS) if (re.test(detail.trim())) return half;
  return null;
}

/** Longest last-play text kept; anything longer is cut at a word boundary. */
const LAST_PLAY_MAX = 160;
function cleanLastPlay(text: string | undefined): string | null {
  const t = (text ?? '').replace(/\s+/g, ' ').trim();
  if (!t) return null;
  if (t.length <= LAST_PLAY_MAX) return t;
  const cut = t.slice(0, LAST_PLAY_MAX);
  return `${cut.slice(0, Math.max(cut.lastIndexOf(' '), 0) || LAST_PLAY_MAX)}…`;
}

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
  const comp = e.competitions[0];
  const home = comp.competitors.find((c) => c.homeAway === 'home');
  const away = comp.competitors.find((c) => c.homeAway === 'away');
  if (!home || !away) return { ok: false, eventId: e.id, error: 'missing home or away competitor' };
  const state = e.status.type.state;
  const hs = parseScore(home.score, state);
  const as = parseScore(away.score, state);
  if (hs == null || as == null) return { ok: false, eventId: e.id, error: 'score is not a whole number' };
  if (state === 'in' && e.status.period < 1) return { ok: false, eventId: e.id, error: 'live game without an inning' };
  const detail = e.status.type.shortDetail ?? e.status.type.detail ?? '';
  const live = state === 'in';
  const half = live ? parseHalf(detail) : null;
  const sit = live ? comp.situation : undefined;
  // Outs and runners only mean something while a half inning is being played.
  const midPlay = half === 'top' || half === 'bottom';
  const hasBases = sit != null && [sit.onFirst, sit.onSecond, sit.onThird].some((b) => typeof b === 'boolean');
  return {
    ok: true,
    game: {
      eventId: e.id,
      startTime: e.date,
      state,
      completed: e.status.type.completed,
      statusName: e.status.type.name,
      statusDescription: e.status.type.description ?? '',
      detail,
      inning: e.status.period,
      half,
      outs: midPlay && typeof sit?.outs === 'number' ? sit.outs : null,
      bases: midPlay && hasBases ? { first: sit?.onFirst === true, second: sit?.onSecond === true, third: sit?.onThird === true } : null,
      lastPlay: live ? cleanLastPlay(sit?.lastPlay?.text) : null,
      home: { espnId: home.team.id, abbr: canonicalAbbr(home.team.abbreviation), score: hs },
      away: { espnId: away.team.id, abbr: canonicalAbbr(away.team.abbreviation), score: as },
    },
  };
}

export type ParsedScoreboard = { ok: true; events: ParsedEvent[] } | { ok: false; error: string };

export function adaptScoreboard(raw: unknown): ParsedScoreboard {
  const parsed = ScoreboardSchema.safeParse(raw);
  if (!parsed.success) return { ok: false, error: 'scoreboard has no events list' };
  return { ok: true, events: parsed.data.events.map(adaptEvent) };
}

/** ET calendar date(s) to ask the scoreboard for. Before 06:00 ET it is still last night's slate, so only yesterday's date. */
export function scoreboardDates(now: Date): string[] {
  const fmt = (d: Date) => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York' }).format(d).replace(/-/g, '');
  const hour = Number(new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', hour: 'numeric', hourCycle: 'h23' }).format(now));
  const today = fmt(now);
  if (hour < 6) return [fmt(new Date(now.getTime() - 24 * 3600 * 1000))];
  return [today];
}

/** 20261030 -> 2026-10-30 */
export const isoDate = (yyyymmdd: string) => `${yyyymmdd.slice(0, 4)}-${yyyymmdd.slice(4, 6)}-${yyyymmdd.slice(6)}`;

const ORD = (n: number) => {
  const s = ['th', 'st', 'nd', 'rd'];
  const v = n % 100;
  return `${n}${s[(v - 20) % 10] ?? s[v] ?? s[0]}`;
};
const HALF_WORD: Record<InningHalf, string> = { top: 'Top', bottom: 'Bottom', middle: 'Middle', end: 'End' };

/** "Top 5th", "Bottom 9th", ... from the inning and half; null when ESPN gave no half. */
export function inningLabel(g: Pick<LiveGame, 'inning' | 'half'>): string | null {
  if (!g.half || g.inning < 1) return null;
  return `${HALF_WORD[g.half]} ${ORD(g.inning)}`;
}

/** "1 out", "2 outs", "0 outs"; null when ESPN gave none. */
export function outsLabel(outs: number | null): string | null {
  if (outs == null) return null;
  return `${outs} ${outs === 1 ? 'out' : 'outs'}`;
}

/** "Bases empty", "Runner on 1st", "Runners on 1st and 3rd", "Bases loaded"; null when unknown. */
export function basesLabel(bases: Bases | null): string | null {
  if (!bases) return null;
  const on = [bases.first && '1st', bases.second && '2nd', bases.third && '3rd'].filter(Boolean) as string[];
  if (on.length === 0) return 'Bases empty';
  if (on.length === 3) return 'Bases loaded';
  return `${on.length === 1 ? 'Runner' : 'Runners'} on ${on.join(' and ')}`;
}

/** MLB clutch input for the budget: the tying run on base or at bat (liveBudget.isClutch). */
export function tyingRunOnBaseOrAtBat(g: Pick<LiveGame, 'home' | 'away' | 'bases'>): boolean {
  const margin = Math.abs(g.home.score - g.away.score);
  if (margin === 0) return true;
  if (!g.bases) return false;
  const runners = [g.bases.first, g.bases.second, g.bases.third].filter(Boolean).length;
  return margin <= runners + 1;
}
