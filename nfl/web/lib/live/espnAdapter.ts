/**
 * ESPN live-feed adapter for the NFL in-game companion (beta).
 *
 * The browser polls ESPN's public scoreboard and summary endpoints (CORS is
 * open). This adapter is a WHITELIST: it reads only the fields listed below and
 * builds new objects from them, so every other field in ESPN's payload
 * (including the pricing/market blocks the NFL summary carries) is dropped
 * before anything is stored. A payload that fails the schema yields
 * `ok: false`, and the UI shows "live data unavailable" rather than a wrong
 * number.
 */
import { z } from 'zod';
import type { GamePhase } from '@/lib/live/liveWp';

export const ESPN_DEFAULT_BASE = 'https://site.api.espn.com';
const NFL_PATH = '/apis/site/v2/sports/football/nfl';

/** Feed base URL. Production uses ESPN; a local simulator can be set for development only. */
export function feedBase(): string {
  const override = process.env.NEXT_PUBLIC_NFL_LIVE_FEED_BASE;
  return override && override.length > 0 ? override.replace(/\/$/, '') : ESPN_DEFAULT_BASE;
}
export const scoreboardUrl = (base: string, yyyymmdd: string) => `${base}${NFL_PATH}/scoreboard?dates=${yyyymmdd}`;
export const summaryUrl = (base: string, eventId: string) => `${base}${NFL_PATH}/summary?event=${encodeURIComponent(eventId)}`;

// ---------- scoreboard (zod objects drop unknown keys) ----------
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
// Every situation field is read leniently: a missing or malformed value becomes null
// for that field alone (never a throw, never a dropped situation).
const SituationSchema = z.object({
  down: z.unknown().optional(),
  distance: z.unknown().optional(),
  yardLine: z.unknown().optional(),
  possession: z.unknown().optional(),
  shortDownDistanceText: z.unknown().optional(),
  possessionText: z.unknown().optional(),
  isRedZone: z.unknown().optional(),
  homeTimeouts: z.unknown().optional(),
  awayTimeouts: z.unknown().optional(),
});
// `situation.lastPlay.text` is read by its own schema rather than added to
// SituationSchema: the last play belongs to the game, not to the down-and-distance
// block, and the whitelist above must keep producing exactly the LiveSituation keys.
const LastPlaySchema = z.object({ lastPlay: z.object({ text: z.unknown().optional() }).optional() });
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
/** Down, distance, ball position and timeouts while a game is live. */
export interface LiveSituation {
  /** ESPN team id with the ball, when given. */
  possession: string | null;
  downDistance: string | null;
  ballOn: string | null;
  redZone: boolean;
  /** Which side has the ball: the possession team id matched against the two competitors. */
  possSide: 'home' | 'away' | null;
  /** 1-4, or null (kickoffs and extra points carry no down). */
  down: number | null;
  /** Yards to go, at least 1, or null. */
  distance: number | null;
  /** Yards from the offense to the opponent's end zone (1-99), nflfastR `yardline_100` semantics; see `yardline100From`. */
  yardline100: number | null;
  /** Timeouts left, 0-3, or null when absent or out of range. */
  homeTimeouts: number | null;
  awayTimeouts: number | null;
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
  /** Halftime or a break between quarters: the clock is not running. */
  inBreak: boolean;
  home: LiveSide;
  away: LiveSide;
  situation: LiveSituation | null;
  /** ESPN's scoreboard one-line description of the most recent play, or null.
   *  The only "what just happened" signal available without the per-game summary. */
  lastPlay: string | null;
}
export type ParsedEvent = { ok: true; game: LiveGame } | { ok: false; eventId: string | null; error: string };

const BREAK_STATUSES = new Set(['STATUS_HALFTIME', 'STATUS_END_PERIOD']);

function parseScore(raw: string | undefined, state: GamePhase): number | null {
  if (raw == null || raw === '') return state === 'pre' ? 0 : null;
  const n = Number(raw);
  return Number.isInteger(n) && n >= 0 ? n : null;
}

const str = (v: unknown): string | null => (typeof v === 'string' && v.length > 0 ? v : null);
const intIn = (v: unknown, lo: number, hi: number): number | null =>
  typeof v === 'number' && Number.isInteger(v) && v >= lo && v <= hi ? v : null;

/**
 * yardline_100 (yards from the offense to the opponent's end zone) from ESPN's
 * situation fields.
 *
 * Rule, in order:
 * 1. `possessionText` "ABBR N" (e.g. "ATL 41"): if ABBR is the team with the
 *    ball, the ball is in its own half and yardline_100 = 100 - N; if ABBR is
 *    the other team, yardline_100 = N. N = 50, or the bare text "50", is
 *    midfield (50) whichever side is named.
 * 2. Only when `possessionText` is absent: ESPN's `yardLine`, which counts
 *    yards from the HOME team's goal line (checked against a real summary: LAR
 *    at home, "LAR 20" -> 20, "KC 48" -> 52, "KC 29" -> 71). Home ball:
 *    100 - yardLine; away ball: yardLine.
 * Anything else (unknown side, unknown abbreviation, out of 1-99) is null.
 */
export function yardline100From(
  possessionText: string | null,
  yardLine: number | null,
  possSide: 'home' | 'away' | null,
  homeAbbr: string,
  awayAbbr: string,
): number | null {
  if (possSide == null) return null;
  const inRange = (n: number) => (Number.isInteger(n) && n >= 1 && n <= 99 ? n : null);
  if (possessionText != null) {
    const t = possessionText.trim();
    if (/^50$/.test(t)) return 50;
    const m = /^([A-Za-z]{2,4})\s+(\d{1,2})$/.exec(t);
    if (!m) return null;
    const n = Number(m[2]);
    if (n === 50) return 50;
    const sideAbbr = m[1].toUpperCase();
    const offense = possSide === 'home' ? homeAbbr : awayAbbr;
    const defense = possSide === 'home' ? awayAbbr : homeAbbr;
    if (sideAbbr === offense.toUpperCase()) return inRange(100 - n);
    if (sideAbbr === defense.toUpperCase()) return inRange(n);
    return null;
  }
  if (yardLine == null) return null;
  return inRange(possSide === 'home' ? 100 - yardLine : yardLine);
}

/**
 * ESPN's scoreboard last-play text, trimmed, or null when absent, blank or not a
 * string. No request of its own: it rides along on the scoreboard poll.
 */
export function lastPlayFrom(rawSituation: unknown): string | null {
  const p = LastPlaySchema.safeParse(rawSituation);
  if (!p.success) return null;
  const t = p.data.lastPlay?.text;
  if (typeof t !== 'string') return null;
  const trimmed = t.trim();
  return trimmed.length > 0 ? trimmed : null;
}

function adaptSituation(raw: unknown, home: LiveSide, away: LiveSide): LiveSituation | null {
  const s = SituationSchema.safeParse(raw);
  if (!s.success) return null;
  const d = s.data;
  const possession = str(d.possession);
  const downDistance = str(d.shortDownDistanceText);
  const ballOn = str(d.possessionText);
  if (possession == null && downDistance == null && ballOn == null) return null;
  const possSide = possession == null ? null : possession === home.espnId ? 'home' : possession === away.espnId ? 'away' : null;
  const yardLine = intIn(d.yardLine, 0, 100);
  return {
    possession,
    downDistance,
    ballOn,
    redZone: d.isRedZone === true,
    possSide,
    down: intIn(d.down, 1, 4),
    distance: intIn(d.distance, 1, 99),
    yardline100: yardline100From(ballOn, yardLine, possSide, home.abbr, away.abbr),
    homeTimeouts: intIn(d.homeTimeouts, 0, 3),
    awayTimeouts: intIn(d.awayTimeouts, 0, 3),
  };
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
  if (state === 'in' && e.status.period < 1) return { ok: false, eventId: e.id, error: 'live game without a period' };
  const homeSide: LiveSide = { espnId: home.team.id, abbr: home.team.abbreviation, score: hs };
  const awaySide: LiveSide = { espnId: away.team.id, abbr: away.team.abbreviation, score: as };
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
      home: homeSide,
      away: awaySide,
      situation: state === 'in' ? adaptSituation(comp.situation, homeSide, awaySide) : null,
      lastPlay: state === 'in' ? lastPlayFrom(comp.situation) : null,
    },
  };
}

export type ParsedScoreboard = { ok: true; events: ParsedEvent[] } | { ok: false; error: string };

export function adaptScoreboard(raw: unknown): ParsedScoreboard {
  const parsed = ScoreboardSchema.safeParse(raw);
  if (!parsed.success) return { ok: false, error: 'scoreboard has no events list' };
  return { ok: true, events: parsed.data.events.map(adaptEvent) };
}

// ---------- summary: drives, plays, box score, team stats ----------
const SpotSchema = z.object({
  down: z.number().int().optional(),
  distance: z.number().int().optional(),
  shortDownDistanceText: z.string().optional(),
  possessionText: z.string().optional(),
  team: z.object({ id: z.string() }).optional(),
});
const PlaySchema = z.object({
  id: z.string().optional(),
  sequenceNumber: z.string(),
  text: z.string().optional(),
  type: z.object({ text: z.string().optional() }).optional(),
  awayScore: z.number().int().nonnegative(),
  homeScore: z.number().int().nonnegative(),
  period: z.object({ number: z.number().int().positive() }),
  clock: z.object({ displayValue: z.string() }),
  wallclock: z.string().optional(),
  scoringPlay: z.boolean().optional(),
  statYardage: z.number().int().optional(),
  isTurnover: z.boolean().optional(),
  isPenalty: z.boolean().optional(),
  start: SpotSchema.optional(),
});
const DriveSchema = z.object({
  id: z.string(),
  description: z.string().optional(),
  team: z.object({ id: z.string(), abbreviation: z.string().optional() }).optional(),
  start: z.object({ period: z.object({ number: z.number().int() }).optional(), clock: z.object({ displayValue: z.string() }).optional(), text: z.string().optional() }).optional(),
  end: z.object({ text: z.string().optional() }).optional(),
  timeElapsed: z.object({ displayValue: z.string() }).optional(),
  yards: z.number().int().optional(),
  isScore: z.boolean().optional(),
  offensivePlays: z.number().int().optional(),
  displayResult: z.string().optional(),
  result: z.string().optional(),
  plays: z.array(z.unknown()).optional(),
});
const DrivesSchema = z.object({
  previous: z.array(z.unknown()).optional(),
  current: z.unknown().optional(),
});

export interface LivePlay {
  /** ESPN sequenceNumber: a stable id for the play, in the order it was logged. A late-logged or corrected play
   *  can get a higher number than its place in the game, so never sort by it; use `order`. */
  seq: number;
  /** Position in ESPN's feed (drives in order, plays in order within each drive), which is game order. Sort by this. */
  order: number;
  period: number;
  clockSec: number;
  homeScore: number;
  awayScore: number;
  text: string;
  scoring: boolean;
  /** ESPN play type text, e.g. "Rush", "Pass Reception", "Punt". */
  type: string;
  /** ESPN team id with the ball at the snap, when given. */
  teamId: string | null;
  driveId: string | null;
  /** "3rd & 4" style text at the snap, when given. */
  downDistance: string | null;
  /** "KC 29" style ball position at the snap, when given. */
  ballOn: string | null;
  yards: number | null;
  turnover: boolean;
  penalty: boolean;
  /** ESPN's wall-clock time of the play (ISO-8601), when given; null otherwise. Used by the game-flow archive. */
  wallclock?: string | null;
}

export interface LiveDrive {
  id: string;
  teamId: string | null;
  abbr: string;
  period: number | null;
  startClock: string;
  startText: string;
  endText: string;
  plays: number | null;
  yards: number | null;
  time: string;
  result: string;
  isScore: boolean;
  /** The drive still under way (ESPN's current drive in a live game). */
  inProgress: boolean;
}

/** Box score categories read from the feed, in display order. Every other category is dropped. */
export const BOX_CATEGORIES = [
  { name: 'passing', label: 'Passing' },
  { name: 'rushing', label: 'Rushing' },
  { name: 'receiving', label: 'Receiving' },
  { name: 'defensive', label: 'Defense' },
  { name: 'interceptions', label: 'Interceptions' },
  { name: 'fumbles', label: 'Fumbles' },
  { name: 'kicking', label: 'Kicking' },
  { name: 'punting', label: 'Punting' },
  { name: 'kickReturns', label: 'Kick returns' },
  { name: 'puntReturns', label: 'Punt returns' },
] as const;
export type BoxCategoryName = (typeof BOX_CATEGORIES)[number]['name'];

export interface BoxRow {
  id: string;
  name: string;
  /** Values as ESPN displays them ("28/43", "7.3", "--"), aligned with the category labels. */
  stats: string[];
}
export interface BoxCategory {
  name: BoxCategoryName;
  label: string;
  columns: string[];
  rows: BoxRow[];
  totals: string[] | null;
}
export interface BoxTeam {
  teamId: string;
  abbr: string;
  categories: BoxCategory[];
}
export interface LiveBox {
  teams: BoxTeam[];
}

/** Team stat lines read from the feed, in display order. */
export const TEAM_STATS = [
  { name: 'totalYards', label: 'Total yards' },
  { name: 'yardsPerPlay', label: 'Yards per play' },
  { name: 'totalOffensivePlays', label: 'Plays' },
  { name: 'netPassingYards', label: 'Passing yards' },
  { name: 'completionAttempts', label: 'Comp/Att' },
  { name: 'rushingYards', label: 'Rushing yards' },
  { name: 'rushingAttempts', label: 'Rushes' },
  { name: 'firstDowns', label: 'First downs' },
  { name: 'thirdDownEff', label: '3rd down' },
  { name: 'fourthDownEff', label: '4th down' },
  { name: 'redZoneAttempts', label: 'Red zone (TD-trips)' },
  { name: 'turnovers', label: 'Turnovers' },
  { name: 'sacksYardsLost', label: 'Sacks-yards lost' },
  { name: 'totalPenaltiesYards', label: 'Penalties-yards' },
  { name: 'possessionTime', label: 'Possession' },
] as const;
export type TeamStatName = (typeof TEAM_STATS)[number]['name'];

export interface TeamStatLine {
  teamId: string;
  abbr: string;
  stats: Partial<Record<TeamStatName, string>>;
}

const BoxAthleteSchema = z.object({
  athlete: z.object({ id: z.string().min(1), displayName: z.string() }),
  stats: z.array(z.string()),
});
const BoxCategorySchema = z.object({
  name: z.string(),
  labels: z.array(z.string()),
  athletes: z.array(z.unknown()),
  totals: z.array(z.string()).optional(),
});
const BoxPlayersTeamSchema = z.object({
  team: z.object({ id: z.string().min(1), abbreviation: z.string().min(1) }),
  statistics: z.array(z.unknown()),
});
const BoxTeamStatsSchema = z.object({
  team: z.object({ id: z.string().min(1), abbreviation: z.string().min(1) }),
  statistics: z.array(z.object({ name: z.string(), displayValue: z.string() }).passthrough()),
});
const BoxSchema = z.object({ players: z.array(z.unknown()).optional(), teams: z.array(z.unknown()).optional() });

/** The player box score by category, or null when ESPN has none yet or it fails the schema (the plays still render). */
export function adaptBox(raw: unknown): LiveBox | null {
  const parsed = BoxSchema.safeParse(raw);
  if (!parsed.success || !parsed.data.players || parsed.data.players.length !== 2) return null;
  const teams: BoxTeam[] = [];
  for (const rawTeam of parsed.data.players) {
    const t = BoxPlayersTeamSchema.safeParse(rawTeam);
    if (!t.success) return null;
    const byName = new Map<string, z.infer<typeof BoxCategorySchema>>();
    for (const c of t.data.statistics) {
      const cat = BoxCategorySchema.safeParse(c);
      if (cat.success) byName.set(cat.data.name, cat.data);
    }
    const categories: BoxCategory[] = [];
    for (const { name, label } of BOX_CATEGORIES) {
      const cat = byName.get(name);
      if (!cat) continue;
      const rows: BoxRow[] = [];
      for (const rawA of cat.athletes) {
        const a = BoxAthleteSchema.safeParse(rawA);
        if (!a.success || a.data.stats.length !== cat.labels.length) continue;
        rows.push({ id: a.data.athlete.id, name: a.data.athlete.displayName, stats: a.data.stats });
      }
      const totals = cat.totals && cat.totals.length === cat.labels.length ? cat.totals : null;
      categories.push({ name, label, columns: cat.labels, rows, totals });
    }
    teams.push({ teamId: t.data.team.id, abbr: t.data.team.abbreviation, categories });
  }
  return { teams };
}

/** Team stat lines, or null when ESPN has none yet. */
export function adaptTeamStats(raw: unknown): TeamStatLine[] | null {
  const parsed = BoxSchema.safeParse(raw);
  if (!parsed.success || !parsed.data.teams || parsed.data.teams.length !== 2) return null;
  const wanted = new Set<string>(TEAM_STATS.map((s) => s.name));
  const out: TeamStatLine[] = [];
  for (const rawTeam of parsed.data.teams) {
    const t = BoxTeamStatsSchema.safeParse(rawTeam);
    if (!t.success) return null;
    const stats: Partial<Record<TeamStatName, string>> = {};
    for (const s of t.data.statistics) {
      if (wanted.has(s.name) && !(s.name in stats)) stats[s.name as TeamStatName] = s.displayValue;
    }
    out.push({ teamId: t.data.team.id, abbr: t.data.team.abbreviation, stats });
  }
  return out;
}

/** "5:32" -> 332, "12.3" -> 12.3, anything else -> null. */
export function parseClock(display: string): number | null {
  const s = display.trim();
  const mmss = /^(\d{1,2}):(\d{2})(?:\.\d+)?$/.exec(s);
  if (mmss) return Number(mmss[1]) * 60 + Number(mmss[2]);
  if (/^\d{1,2}(?:\.\d+)?$/.test(s)) return Number(s);
  return null;
}

const nonEmpty = (s: string | undefined) => (s && s.trim().length > 0 ? s : null);

export type ParsedSummary =
  | { ok: true; plays: LivePlay[]; drives: LiveDrive[]; skipped: number; box: LiveBox | null; teamStats: TeamStatLine[] | null }
  | { ok: false; error: string };

/**
 * Plays (in sequence order) and drives, read from `drives.previous` plus
 * `drives.current`, along with the box score and team stats. Individual
 * malformed plays are skipped and counted; a summary where most plays fail is
 * treated as unavailable rather than drawn from a fraction of the game.
 */
export function adaptSummary(raw: unknown): ParsedSummary {
  if (typeof raw !== 'object' || raw === null) return { ok: false, error: 'summary is not an object' };
  const rawDrives = (raw as { drives?: unknown }).drives;
  const box = adaptBox((raw as { boxscore?: unknown }).boxscore);
  const teamStats = adaptTeamStats((raw as { boxscore?: unknown }).boxscore);
  if (rawDrives === undefined) {
    // Before kickoff ESPN sends no drives at all.
    return { ok: true, plays: [], drives: [], skipped: 0, box, teamStats };
  }
  const ds = DrivesSchema.safeParse(rawDrives);
  if (!ds.success) return { ok: false, error: 'summary drives block failed the schema' };
  const entries: { raw: unknown; current: boolean }[] = [
    ...(ds.data.previous ?? []).map((d) => ({ raw: d, current: false })),
    ...(ds.data.current !== undefined ? [{ raw: ds.data.current, current: true }] : []),
  ];

  const plays: LivePlay[] = [];
  const drives: LiveDrive[] = [];
  const seenDrives = new Set<string>();
  const seenPlays = new Set<string>();
  let skipped = 0;
  for (const { raw: rd, current } of entries) {
    const d = DriveSchema.safeParse(rd);
    if (!d.success) {
      skipped += 1;
      continue;
    }
    const dr = d.data;
    if (seenDrives.has(dr.id)) continue;
    seenDrives.add(dr.id);
    drives.push({
      id: dr.id,
      teamId: dr.team?.id ?? null,
      abbr: dr.team?.abbreviation ?? '',
      period: dr.start?.period?.number ?? null,
      startClock: dr.start?.clock?.displayValue ?? '',
      startText: dr.start?.text ?? '',
      endText: dr.end?.text ?? '',
      plays: dr.offensivePlays ?? null,
      yards: dr.yards ?? null,
      time: dr.timeElapsed?.displayValue ?? '',
      result: dr.displayResult ?? dr.result ?? '',
      isScore: dr.isScore === true,
      inProgress: current,
    });
    for (const p of dr.plays ?? []) {
      const r = PlaySchema.safeParse(p);
      const clockSec = r.success ? parseClock(r.data.clock.displayValue) : null;
      const seq = r.success ? Number(r.data.sequenceNumber) : NaN;
      if (!r.success || clockSec == null || !Number.isFinite(seq)) {
        skipped += 1;
        continue;
      }
      const key = r.data.id ?? `s${seq}`;
      if (seenPlays.has(key)) continue;
      seenPlays.add(key);
      plays.push({
        seq,
        order: plays.length,
        period: r.data.period.number,
        clockSec,
        homeScore: r.data.homeScore,
        awayScore: r.data.awayScore,
        text: r.data.text ?? '',
        scoring: r.data.scoringPlay === true,
        type: r.data.type?.text ?? '',
        teamId: r.data.start?.team?.id ?? dr.team?.id ?? null,
        driveId: dr.id,
        downDistance: nonEmpty(r.data.start?.shortDownDistanceText),
        ballOn: nonEmpty(r.data.start?.possessionText),
        yards: r.data.statYardage ?? null,
        turnover: r.data.isTurnover === true,
        penalty: r.data.isPenalty === true,
        wallclock: nonEmpty(r.data.wallclock),
      });
    }
  }
  const total = plays.length + skipped;
  if (total > 0 && skipped / total > 0.5) return { ok: false, error: `${skipped} of ${total} plays failed the schema` };
  plays.sort((a, b) => a.order - b.order);
  return { ok: true, plays, drives, skipped, box, teamStats };
}

/** ET calendar date(s) to ask the scoreboard for. Before 06:00 ET last night's games may still be on. */
export function scoreboardDates(now: Date): string[] {
  const fmt = (d: Date) => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York' }).format(d).replace(/-/g, '');
  const hour = Number(new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', hour: 'numeric', hourCycle: 'h23' }).format(now));
  const today = fmt(now);
  if (hour < 6) return [fmt(new Date(now.getTime() - 24 * 3600 * 1000)), today];
  return [today];
}

/** Next poll delay for the scoreboard, from the games being tracked (null = stop). */
export function scoreboardPollMs(games: readonly Pick<LiveGame, 'state' | 'inBreak'>[]): number | null {
  if (games.length === 0) return 60_000;
  if (games.some((g) => g.state === 'in' && !g.inBreak)) return 15_000;
  if (games.some((g) => g.state === 'in' || g.state === 'pre')) return 60_000;
  return null;
}
export const SUMMARY_POLL_MS = 30_000;
