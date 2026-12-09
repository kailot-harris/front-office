/**
 * Forecast ledger figures (Four-Model Scoreboard, front-office#297). No React here, so
 * plain Node can import it (tools/test_ledger_stats.mjs).
 *
 * One place that turns a sport's `forecast_ledger.json` (ledger contract v1, SB-1) into
 * the numbers shown by the Model hub "Track record" tab (SB-6, front-office#299), the
 * team page "Model vs reality" section (SB-7, front-office#300) and, later, the
 * scoreboard page (SB-9, front-office#301). Those must never compute a figure differently,
 * so they all read it from here.
 *
 * Definitions match each sport's projections_diagnostics.json genuine block:
 * - A row counts once its result is known (`home_won` is not null).
 * - The pick is the home team when its probability is 0.5 or more.
 * - Brier score uses probabilities clipped to [1e-6, 1 - 1e-6].
 * - Skill against a baseline is 1 - Brier(model) / Brier(baseline). Against a coin
 *   flip that is the diagnostics' brierSkillScore.
 * - Calibration uses ten bins of the home win probability, 0-10% to 90-100%; the last
 *   bin includes 100%.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */

export type LedgerKind = 'genuine' | 'backtest';

export interface LedgerRow {
  game_id: string;
  game_date: string;
  game_start: string;
  home_team: string;
  away_team: string;
  kind: LedgerKind;
  forecast_generated_at: string;
  home_win_probability: number;
  baseline_coin_flip: number;
  baseline_home_record: number;
  home_won: boolean | null;
}

export interface ForecastLedger {
  schema_version: 1;
  sport: string;
  season: string;
  generated_at: string;
  rows: LedgerRow[];
}

/** Owner decision 2026-12-09: below this many genuine results, show "early days". */
export const TRACK_RECORD_MIN_GENUINE = 50;
/** Owner decision 2026-12-09: below this many finished games, hide the team section. */
export const MODEL_VS_REALITY_MIN_GAMES = 10;

export const LEDGER_FILE = 'forecast_ledger.json';

const clip = (p: number): number => Math.min(Math.max(p, 1e-6), 1 - 1e-6);
const round4 = (x: number): number => Math.round(x * 1e4) / 1e4;
const outcome = (r: LedgerRow): number => (r.home_won ? 1 : 0);

/** Rows of one kind whose result is known, in ledger order. */
export function resolvedRows(ledger: ForecastLedger, kind: LedgerKind): LedgerRow[] {
  return ledger.rows.filter((r) => r.kind === kind && r.home_won !== null);
}

export interface CalibrationBin {
  bin: string;
  midpoint: number;
  count: number;
  meanPredicted: number | null;
  observedRate: number | null;
}

export interface KindSummary {
  kind: LedgerKind;
  /** Forecasts of this kind, including games not played yet. */
  forecasts: number;
  /** Forecasts with a known result; every figure below uses only these. */
  games: number;
  /** Below the minimum sample (genuine only; backtests are never "early days"). */
  earlyDays: boolean;
  /** Share of games where the pick won. Null with no games. */
  accuracy: number | null;
  /** Same, for the "home team plus record" baseline's pick. */
  baselineHomeRecordAccuracy: number | null;
  brier: number | null;
  brierCoinFlip: number | null;
  brierHomeRecord: number | null;
  /** 1 - Brier / Brier(coin flip). Positive means better than a coin flip. */
  skillVsCoinFlip: number | null;
  /** 1 - Brier / Brier(home team plus record). */
  skillVsHomeRecord: number | null;
  logLoss: number | null;
  calibration: CalibrationBin[];
  /** Count-weighted mean gap between predicted and observed rate across bins. */
  calibrationError: number | null;
  firstGameDate: string | null;
  lastGameDate: string | null;
}

function brierOf(rows: LedgerRow[], prob: (r: LedgerRow) => number): number {
  return rows.reduce((s, r) => s + (clip(prob(r)) - outcome(r)) ** 2, 0) / rows.length;
}

function calibrationOf(rows: LedgerRow[]): { bins: CalibrationBin[]; error: number | null } {
  const sums = Array.from({ length: 10 }, () => ({ n: 0, p: 0, y: 0 }));
  for (const r of rows) {
    const i = Math.min(Math.floor(r.home_win_probability * 10), 9);
    sums[i].n += 1;
    sums[i].p += r.home_win_probability;
    sums[i].y += outcome(r);
  }
  let err = 0;
  const bins = sums.map((s, i) => {
    const meanPredicted = s.n ? round4(s.p / s.n) : null;
    const observedRate = s.n ? round4(s.y / s.n) : null;
    if (s.n) err += (s.n / rows.length) * Math.abs(s.p / s.n - s.y / s.n);
    return {
      bin: `${i * 10}-${(i + 1) * 10}%`,
      midpoint: (i * 10 + 5) / 100,
      count: s.n,
      meanPredicted,
      observedRate,
    };
  });
  return { bins, error: rows.length ? round4(err) : null };
}

/** Headline figures for one kind of row (SB-6 headline and its hindsight column). */
export function summarizeKind(ledger: ForecastLedger, kind: LedgerKind): KindSummary {
  const forecasts = ledger.rows.filter((r) => r.kind === kind).length;
  const rows = resolvedRows(ledger, kind);
  const n = rows.length;
  const { bins, error } = calibrationOf(rows);
  const empty = {
    accuracy: null,
    baselineHomeRecordAccuracy: null,
    brier: null,
    brierCoinFlip: null,
    brierHomeRecord: null,
    skillVsCoinFlip: null,
    skillVsHomeRecord: null,
    logLoss: null,
    firstGameDate: null,
    lastGameDate: null,
  };
  const earlyDays = kind === 'genuine' && n < TRACK_RECORD_MIN_GENUINE;
  if (n === 0) return { kind, forecasts, games: 0, earlyDays, ...empty, calibration: bins, calibrationError: null };

  const pickRight = (p: number, r: LedgerRow): boolean => (p >= 0.5) === (r.home_won === true);
  const brier = brierOf(rows, (r) => r.home_win_probability);
  const brierCoinFlip = brierOf(rows, (r) => r.baseline_coin_flip);
  const brierHomeRecord = brierOf(rows, (r) => r.baseline_home_record);
  const logLoss =
    -rows.reduce((s, r) => {
      const p = clip(r.home_win_probability);
      return s + (r.home_won ? Math.log(p) : Math.log(1 - p));
    }, 0) / n;
  const dates = rows.map((r) => r.game_date).sort();

  return {
    kind,
    forecasts,
    games: n,
    earlyDays,
    accuracy: round4(rows.filter((r) => pickRight(r.home_win_probability, r)).length / n),
    baselineHomeRecordAccuracy: round4(rows.filter((r) => pickRight(r.baseline_home_record, r)).length / n),
    brier: round4(brier),
    brierCoinFlip: round4(brierCoinFlip),
    brierHomeRecord: round4(brierHomeRecord),
    skillVsCoinFlip: round4(1 - brier / brierCoinFlip),
    skillVsHomeRecord: round4(1 - brier / brierHomeRecord),
    logLoss: round4(logLoss),
    calibration: bins,
    calibrationError: error,
    firstGameDate: dates[0],
    lastGameDate: dates[dates.length - 1],
  };
}

export interface TrackRecord {
  sport: string;
  season: string;
  /** The ledger's own stamp; show it as the freshness date. */
  generatedAt: string;
  genuine: KindSummary;
  backtest: KindSummary;
}

/** Everything the Track record tab shows (SB-6). */
export function trackRecord(ledger: ForecastLedger): TrackRecord {
  return {
    sport: ledger.sport,
    season: ledger.season,
    generatedAt: ledger.generated_at,
    genuine: summarizeKind(ledger, 'genuine'),
    backtest: summarizeKind(ledger, 'backtest'),
  };
}

export interface TeamGame {
  gameId: string;
  gameDate: string;
  opponent: string;
  home: boolean;
  /** The model's win probability for this team. */
  teamWinProbability: number;
  /** The model picked this team: the home team at 0.5 or more, the away team below it. */
  pick: boolean;
  won: boolean;
  /** |result - probability|: 1 is the largest possible miss. */
  miss: number;
}

export interface ModelVsReality {
  team: string;
  kind: LedgerKind;
  games: number;
  /** Sum of the model's win probabilities for this team. */
  expectedWins: number;
  actualWins: number;
  /** Games the team won when the model made the opponent the pick. */
  wonAsUnderdog: number;
  /** Games the team lost when the model made it the pick. */
  lostAsFavourite: number;
  /** Largest misses first. */
  biggestMisses: TeamGame[];
}

function teamGames(rows: LedgerRow[], team: string): TeamGame[] {
  const out: TeamGame[] = [];
  for (const r of rows) {
    const home = r.home_team === team;
    if (!home && r.away_team !== team) continue;
    const p = home ? r.home_win_probability : 1 - r.home_win_probability;
    const won = home ? r.home_won === true : r.home_won === false;
    out.push({
      gameId: r.game_id,
      gameDate: r.game_date,
      opponent: home ? r.away_team : r.home_team,
      home,
      teamWinProbability: round4(p),
      pick: home ? r.home_win_probability >= 0.5 : r.home_win_probability < 0.5,
      won,
      miss: round4(Math.abs((won ? 1 : 0) - p)),
    });
  }
  return out;
}

/**
 * One team's expected against actual wins (SB-7). Uses genuine rows when the team has
 * at least MODEL_VS_REALITY_MIN_GAMES finished genuine games, otherwise backtest rows
 * with the same minimum. Null means hide the section.
 */
export function modelVsReality(ledger: ForecastLedger, team: string, missesShown = 5): ModelVsReality | null {
  for (const kind of ['genuine', 'backtest'] as const) {
    const games = teamGames(resolvedRows(ledger, kind), team);
    if (games.length < MODEL_VS_REALITY_MIN_GAMES) continue;
    const biggestMisses = [...games]
      .sort((a, b) => b.miss - a.miss || b.gameDate.localeCompare(a.gameDate))
      .slice(0, missesShown);
    return {
      team,
      kind,
      games: games.length,
      expectedWins: round4(games.reduce((s, g) => s + g.teamWinProbability, 0)),
      actualWins: games.filter((g) => g.won).length,
      wonAsUnderdog: games.filter((g) => g.won && !g.pick).length,
      lostAsFavourite: games.filter((g) => !g.won && g.pick).length,
      biggestMisses,
    };
  }
  return null;
}

/**
 * Days between the ledger's last finished game and its `generated_at` after which, with
 * no games still to play, the season counts as over (SB-6 "out of season" state).
 */
export const OFF_SEASON_GAP_DAYS = 14;

export interface LedgerSeasonStatus {
  season: string;
  /** False once every forecast has a result and the last game is OFF_SEASON_GAP_DAYS old. */
  inSeason: boolean;
  /** Forecasts of either kind still waiting for a result. */
  pending: number;
  /** First and last finished game of either kind; null with none. */
  firstGameDate: string | null;
  lastGameDate: string | null;
}

/**
 * Whether the ledger's season is still being played (SB-6). A published ledger keeps the
 * finished season until the next one starts (docs/forecast-ledger.md, season rollover),
 * so out of season the tab shows that season, dated by its last game. An empty ledger is
 * a season that has just started.
 */
export function ledgerSeasonStatus(ledger: ForecastLedger): LedgerSeasonStatus {
  const pending = ledger.rows.filter((r) => r.home_won === null).length;
  const dates = ledger.rows.filter((r) => r.home_won !== null).map((r) => r.game_date).sort();
  const firstGameDate = dates.length ? dates[0] : null;
  const lastGameDate = dates.length ? dates[dates.length - 1] : null;
  let inSeason = true;
  if (pending === 0 && lastGameDate) {
    const gapDays = (Date.parse(ledger.generated_at) - Date.parse(`${lastGameDate}T00:00:00Z`)) / 86_400_000;
    inSeason = !(gapDays > OFF_SEASON_GAP_DAYS);
  }
  return { season: ledger.season, inSeason, pending, firstGameDate, lastGameDate };
}

/**
 * Actual wins minus expected wins (SB-7 reading). Positive: the team won more games than
 * the model's probabilities added up to. Rounded to 4 places like the other figures.
 */
export function winsAboveExpected(m: ModelVsReality): number {
  return round4(m.actualWins - m.expectedWins);
}

/**
 * True when the game went against the model's pick for this team, by the same rule as
 * `wonAsUnderdog` and `lostAsFavourite` (the ledger's pick: the home team at 0.5 or more). The
 * biggest-misses list shows only these, so it never calls a right pick a miss.
 */
export function pickWasWrong(g: TeamGame): boolean {
  return g.won !== g.pick;
}
