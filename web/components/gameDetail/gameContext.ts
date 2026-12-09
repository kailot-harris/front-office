/**
 * Joins one game from matchups_slates.json to the postseason payloads that hold
 * more about it (front-office#284, E2-3, WNBA half).
 *
 * Only matchups_slates.json carries an ESPN game id. playoff_bracket_2026.json
 * and finals_game_predictions_2026.json list their games by date and team pair,
 * so the join key is (date, the two teams in either order). No figure is derived
 * here: every number the panel shows is read off one of these payloads.
 */
import type { Matchup } from '@/lib/matchupTypes';
import type {
  BracketSeries,
  FinalsGamePrediction,
  FinalsGamePredictionSet,
  PlayoffBracketSeason,
} from '@/lib/playoffTypes';

/** Order-free key for a game: "YYYY-MM-DD|A|B" with the team codes sorted. */
export function gameKey(date: string, teamA: string, teamB: string): string {
  const [a, b] = [teamA.toUpperCase(), teamB.toUpperCase()].sort();
  return `${date}|${a}|${b}`;
}

/** gameKey -> ESPN game id, for every game in the matchups payload. */
export function buildGameIdIndex(
  matchups: readonly Pick<Matchup, 'game_id' | 'game_date' | 'home_team' | 'away_team'>[],
): Record<string, string> {
  const out: Record<string, string> = {};
  for (const g of matchups) out[gameKey(g.game_date, g.home_team, g.away_team)] = g.game_id;
  return out;
}

/** The playoff series a postseason game belongs to, and which game of it this was. */
export interface SeriesContext {
  series: BracketSeries;
  /** 1-based position of the game in the series. */
  gameNumber: number;
}

/** The Finals per-game forecast row for a Finals game, with the pairing it belongs to. */
export interface FinalsContext {
  game: FinalsGamePrediction;
  set: FinalsGamePredictionSet;
}

export interface GameContext {
  series: SeriesContext | null;
  finals: FinalsContext | null;
}

export function findSeriesContext(
  game: Pick<Matchup, 'game_date' | 'home_team' | 'away_team' | 'season_type'>,
  bracket: PlayoffBracketSeason | null | undefined,
): SeriesContext | null {
  if (game.season_type !== 'postseason' || !bracket?.series) return null;
  const key = gameKey(game.game_date, game.home_team, game.away_team);
  for (const series of bracket.series) {
    const idx = (series.games ?? []).findIndex((g) => gameKey(g.gameDate, g.teamA, g.teamB) === key);
    if (idx >= 0) return { series, gameNumber: idx + 1 };
  }
  return null;
}

export function findFinalsContext(
  game: Pick<Matchup, 'game_date' | 'home_team' | 'away_team' | 'season_type'>,
  finals: FinalsGamePredictionSet | null | undefined,
): FinalsContext | null {
  if (game.season_type !== 'postseason' || !finals?.matchup || !Array.isArray(finals.games)) return null;
  const { teamHighAbbr, teamLowAbbr } = finals.matchup;
  if (gameKey('', game.home_team, game.away_team) !== gameKey('', teamHighAbbr, teamLowAbbr)) return null;
  const row = finals.games.find((g) => g.gameDate === game.game_date);
  return row ? { game: row, set: finals } : null;
}

export function findGameContext(
  game: Pick<Matchup, 'game_date' | 'home_team' | 'away_team' | 'season_type'>,
  bracket: PlayoffBracketSeason | null | undefined,
  finals: FinalsGamePredictionSet | null | undefined,
): GameContext {
  return { series: findSeriesContext(game, bracket), finals: findFinalsContext(game, finals) };
}

/** App-relative link that opens a game in the panel on the Matchups page. */
export function gamePanelHref(gameId: string): string {
  return `/matchups?game=${encodeURIComponent(gameId)}`;
}
