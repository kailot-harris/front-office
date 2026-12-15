/**
 * Minimal ESPN WNBA scoreboard adapter for the live cards (front-office#351).
 *
 * Modelled on NBA_analytics lib/live/espnAdapter.ts, cut down to what the cards need: game state,
 * period, clock, score and ESPN's status detail. It is a WHITELIST: it reads only the fields
 * listed below and builds new objects from them, so every other field in ESPN's payload
 * (including any pricing or market fields) is dropped before anything is stored. A payload that
 * fails the schema yields `ok: false`, and the UI shows the published data rather than a wrong
 * number.
 *
 * Only components/live/useLiveScoreboard.ts may build these URLs; it polls them through the
 * shared request budget (components/fo-shared/liveBudget.js, front-office#350).
 */
import { z } from 'zod';

export const ESPN_DEFAULT_BASE = 'https://site.api.espn.com';
const WNBA_PATH = '/apis/site/v2/sports/basketball/wnba';

/** Feed base URL. Production uses ESPN; a local simulator can be set for development only. */
export function feedBase(): string {
  const override = process.env.NEXT_PUBLIC_WNBA_LIVE_FEED_BASE;
  return override && override.length > 0 ? override.replace(/\/$/, '') : ESPN_DEFAULT_BASE;
}
export const scoreboardUrl = (base: string, yyyymmdd: string) => `${base}${WNBA_PATH}/scoreboard?dates=${yyyymmdd}`;

// ---------- schemas (zod objects drop unknown keys) ----------
const CompetitorSchema = z.object({
  homeAway: z.enum(['home', 'away']),
  score: z.string().optional(),
  team: z.object({ id: z.string().min(1), abbreviation: z.string().min(1) }),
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
const EventSchema = z.object({
  id: z.string().min(1),
  date: z.string().min(1),
  status: StatusSchema,
  competitions: z.array(z.object({ competitors: z.array(CompetitorSchema).length(2) })).min(1),
});
const ScoreboardSchema = z.object({ events: z.array(z.unknown()) });

export type GamePhase = 'pre' | 'in' | 'post';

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
  /** ESPN's short status line, e.g. "5:00 - 2nd" or "Final". */
  detail: string;
  period: number;
  clockSec: number;
  displayClock: string;
  /** Halftime or a break between quarters: the clock is not running. */
  inBreak: boolean;
  home: LiveSide;
  away: LiveSide;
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
