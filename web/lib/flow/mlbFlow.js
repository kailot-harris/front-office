/**
 * MLB on the shared flow layer (front-office#434, PAR-6; epic #419). Framework-free ES module,
 * types in mlbFlow.d.ts. MLB supplies only these two things to the shared layer
 * (components/fo-shared/live/flow/contracts.js):
 *
 *   createMlbWpModel(raw)  the SportWpModel: the site's own win-expectancy model
 *                          (components/fo-shared/live/wp/mlbLiveWp.js over the exported
 *                          public/data/live/live_wp_model.json, front-office#433)
 *   createMlbAdapter(o)    the SportFlowAdapter: MLB Stats API play-by-play to archive rows,
 *                          game state to model inputs, and the replay/chart axis
 *
 * Play-by-play source: MLB Stats API (statsapi.mlb.com), the same source the model was fitted
 * on, keyed by game_pk like the rest of MLB's data. Requests list their `fields`, so no
 * win-probability or other provider figure is ever read (ADR 0002).
 *
 * One archive play per plate appearance (and per non-plate-appearance play the feed records,
 * such as a caught stealing that ends an inning). The play's `mlb` block holds the half, and
 * the outs and runners after the play. `homeWp` is the model's value for the state after the
 * play: the state before the next plate appearance (mlbLiveWp.nextState), or the result when
 * the play ends the game.
 *
 * Pre-game input: `wpInputs = { pregameHomeWp, postseason }`, the site's logged pre-game home
 * win probability (forecast_ledger.json `home_win_probability`) and 1 for a postseason game
 * (extra innings start with the bases empty). A game with no logged probability has no
 * inputs, so its archive stores no curve (never a stand-in).
 */
import { liveHomeWp, parseMlbLiveWpModel, basesMask } from '../../components/fo-shared/live/wp/mlbLiveWp.js';

export const SPORT = 'mlb';
export const REGULATION_INNINGS = 9;
export const STATSAPI = 'https://statsapi.mlb.com';
/** Game types archived: regular season and the four postseason rounds (no spring, exhibition or All-Star). */
export const GAME_TYPES = ['R', 'F', 'D', 'L', 'W'];
export const POSTSEASON_TYPES = ['F', 'D', 'L', 'W'];
const CALLED_OFF = /postponed|cancel|suspended/i;

const SCHEDULE_FIELDS = 'dates,date,games,gamePk,gameDate,officialDate,gameType,status,abstractGameState,detailedState,linescore,currentInning';
const FEED_FIELDS = [
  'gameData', 'game', 'pk', 'type', 'season', 'datetime', 'officialDate', 'status', 'abstractGameState', 'detailedState',
  'teams', 'home', 'away', 'id', 'abbreviation', 'name',
  'liveData', 'linescore', 'runs', 'plays', 'allPlays', 'result', 'eventType', 'description', 'awayScore', 'homeScore',
  'about', 'inning', 'isTopInning', 'startTime', 'endTime', 'isComplete', 'count', 'outs',
  'matchup', 'batter', 'pitcher', 'postOnFirst', 'postOnSecond', 'postOnThird',
].join(',');

export const scheduleUrl = (date, base = STATSAPI) =>
  `${base}/api/v1/schedule?sportId=1&date=${date}&gameType=${GAME_TYPES.join(',')}&hydrate=linescore&fields=${SCHEDULE_FIELDS}`;
export const feedUrl = (gamePk, base = STATSAPI) => `${base}/api/v1.1/game/${gamePk}/feed/live?fields=${FEED_FIELDS}`;

/** The US Eastern calendar date of an ISO time (MLB files games under the local date). */
export function scheduleDate(iso) {
  const parts = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(iso));
  return parts;
}

const isObj = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const nonNegInt = (v) => Number.isInteger(v) && v >= 0;

// ---------------------------------------------------------------- play-by-play -> archive rows
/** Games on a schedule date, or { ok: false, error }. */
export async function listGames(date, fetchJson, base = STATSAPI) {
  const js = await fetchJson(scheduleUrl(date, base));
  if (!isObj(js) || !Array.isArray(js.dates)) return { ok: false, error: 'schedule: no dates list' };
  const games = [];
  for (const d of js.dates) {
    for (const g of d.games ?? []) {
      if (!Number.isInteger(g.gamePk) || typeof g.gameDate !== 'string') return { ok: false, error: 'schedule: game without gamePk or gameDate' };
      if (g.officialDate && g.officialDate !== date) continue; // a resumed game listed under its new date
      const detailed = g.status?.detailedState ?? '';
      const inning = g.linescore?.currentInning;
      games.push({
        gameId: String(g.gamePk),
        startTime: g.gameDate,
        final: g.status?.abstractGameState === 'Final' && !CALLED_OFF.test(detailed),
        calledOff: CALLED_OFF.test(detailed),
        otPeriods: Number.isInteger(inning) ? Math.max(0, inning - REGULATION_INNINGS) : 0,
        gameType: typeof g.gameType === 'string' ? g.gameType : null,
      });
    }
  }
  return { ok: true, games };
}

function basesAfter(m) {
  return basesMask(isObj(m?.postOnFirst), isObj(m?.postOnSecond), isObj(m?.postOnThird));
}

/** Archive rows from a parsed feed (no homeWp, wpInputs or model version: the producer adds them). */
export function rowsFromFeed(feed, generatedAt) {
  const gd = feed?.gameData;
  const plays = feed?.liveData?.plays?.allPlays;
  if (!isObj(gd) || !Array.isArray(plays)) return { ok: false, error: 'feed: no gameData or plays' };
  if (gd.status?.abstractGameState !== 'Final') return { ok: false, error: 'feed: game is not final' };
  const team = (side) => {
    const t = gd.teams?.[side];
    const runs = feed.liveData?.linescore?.teams?.[side]?.runs;
    return { id: String(t?.id ?? ''), abbr: t?.abbreviation ?? '', name: t?.name ?? '', score: runs };
  };
  const home = team('home');
  const away = team('away');
  if (!home.id || !home.abbr || !away.id || !away.abbr) return { ok: false, error: 'feed: team id or code missing' };
  if (!nonNegInt(home.score) || !nonNegInt(away.score)) return { ok: false, error: 'feed: final score missing' };
  const rows = [];
  let prevHome = 0;
  let prevAway = 0;
  for (const p of plays) {
    if (p?.about?.isComplete === false) continue;
    const inning = p?.about?.inning;
    const outs = p?.count?.outs;
    const hs = p?.result?.homeScore;
    const as = p?.result?.awayScore;
    if (!Number.isInteger(inning) || inning < 1 || !Number.isInteger(outs) || outs < 0 || outs > 3 || !nonNegInt(hs) || !nonNegInt(as)) {
      return { ok: false, error: `feed: play ${rows.length} has no inning, outs or score` };
    }
    const top = p.about.isTopInning === true;
    const ids = [p.matchup?.batter?.id, p.matchup?.pitcher?.id].filter((x) => x != null).map(String);
    rows.push({
      period: inning,
      clockSec: 0,
      wallclock: p.about.endTime ?? p.about.startTime ?? null,
      homeScore: hs,
      awayScore: as,
      side: top ? 'away' : 'home',
      type: p.result?.eventType ?? '',
      text: typeof p.result?.description === 'string' ? p.result.description : null,
      scoring: hs + as > prevHome + prevAway,
      athleteIds: ids,
      mlb: { half: top ? 'top' : 'bottom', outs, bases: outs >= 3 ? 0 : basesAfter(p.matchup) },
    });
    prevHome = hs;
    prevAway = as;
  }
  if (rows.length === 0) return { ok: false, error: 'feed: no plays' };
  const last = rows[rows.length - 1];
  if (last.homeScore !== home.score || last.awayScore !== away.score) return { ok: false, error: 'feed: last play score differs from the final score' };
  return {
    ok: true,
    rows: {
      gameId: String(gd.game?.pk),
      season: Number(gd.game?.season),
      date: gd.datetime?.officialDate,
      generatedAt,
      gameType: gd.game?.type ?? null,
      home,
      away,
      plays: rows,
    },
  };
}

// ---------------------------------------------------------------- game state -> model inputs
/** Model input after each archived play: the state before the next plate appearance. */
export function modelInputs(game) {
  const w = game.wpInputs ?? {};
  const postseason = w.postseason === 1;
  return game.plays.map((p) => ({
    state: 'in',
    pregameHomeProb: w.pregameHomeWp ?? null,
    inning: p.period,
    half: p.mlb?.half ?? null,
    outs: p.mlb?.outs ?? null,
    bases: p.mlb?.bases ?? null,
    lead: p.homeScore - p.awayScore,
    postseason,
  }));
}

/**
 * Model input for a live scoreboard game (components/live espnAdapter LiveGame) and its logged
 * pre-game probability. ESPN's "Mid" and "End" are a finished top or bottom half (3 outs).
 */
export function liveInput({ game, pregameHomeWp, postseason = false }) {
  const lead = game.home.score - game.away.score;
  const base = { state: game.state, pregameHomeProb: pregameHomeWp ?? null, lead, postseason };
  if (game.state !== 'in') return base;
  if (game.half === 'middle') return { ...base, inning: game.inning, half: 'top', outs: 3, bases: 0 };
  if (game.half === 'end') return { ...base, inning: game.inning, half: 'bottom', outs: 3, bases: 0 };
  const bases = game.bases ? basesMask(game.bases.first, game.bases.second, game.bases.third) : null;
  return { ...base, inning: game.inning, half: game.half, outs: game.outs, bases };
}

// ---------------------------------------------------------------- replay and chart
/** Chart x: outs played so far (3 per half-inning), after the play. */
export function gameSec(p) {
  const half = p.mlb?.half === 'bottom' ? 3 : 0;
  return (p.period - 1) * 6 + half + Math.min(3, p.mlb?.outs ?? 0);
}
/** Replay step: one half-inning per burst. */
export const burstOf = (p) => (p.period - 1) * 2 + (p.mlb?.half === 'bottom' ? 1 : 0);

// ---------------------------------------------------------------- the two things MLB supplies
/** The SportWpModel over the exported model, or throws when the export fails its check. */
export function createMlbWpModel(raw) {
  const r = parseMlbLiveWpModel(raw);
  if (!r.ok) throw new Error(`live_wp_model.json: ${r.error}`);
  const model = r.model;
  return { sport: SPORT, version: model.modelVersion, homeWp: (x) => liveHomeWp({ ...x, model }) };
}

/**
 * Logged pre-game inputs per game from the forecast ledger rows ({ game_id,
 * home_win_probability }) and the game types seen. Null when the ledger has no usable row.
 */
export function pregameLookup(ledgerRows) {
  const byId = new Map();
  for (const r of ledgerRows ?? []) {
    const p = r?.home_win_probability;
    if (typeof r?.game_id === 'string' && typeof p === 'number' && p > 0 && p < 1) byId.set(r.game_id, p);
  }
  return byId;
}

/**
 * The SportFlowAdapter. o.pregame: Map game_id -> logged pre-game home probability.
 * o.base: feed base URL. Game types are recorded as games are listed (the postseason flag).
 */
export function createMlbAdapter({ pregame, base = STATSAPI } = {}) {
  const gameTypes = new Map();
  return {
    sport: SPORT,
    regulationPeriods: REGULATION_INNINGS,
    scheduleDate,
    async listGames(date, fetchJson) {
      const r = await listGames(date, fetchJson, base);
      if (r.ok) for (const g of r.games) gameTypes.set(g.gameId, g.gameType);
      return r;
    },
    async buildArchive(gameId, { fetchJson, generatedAt }) {
      const r = rowsFromFeed(await fetchJson(feedUrl(gameId, base)), generatedAt);
      if (r.ok) delete r.rows.gameType;
      return r;
    },
    /** Null without a logged pre-game probability or a known game type (never guessed). */
    wpInputsFor(gameId) {
      const p = pregame?.get(gameId);
      const type = gameTypes.get(gameId);
      if (p == null || !GAME_TYPES.includes(type)) return null;
      return { pregameHomeWp: p, postseason: POSTSEASON_TYPES.includes(type) ? 1 : 0 };
    },
    modelInputs,
    liveInput,
    gameSec,
    burstOf,
    gameTypes,
  };
}
