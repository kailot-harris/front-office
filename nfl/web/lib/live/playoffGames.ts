/**
 * Playoff games on the live surfaces (NFL_analytics#516).
 *
 * They come from postseason.json and are added to the lists the live wall, Live today and
 * Matchups follow. They are never written to matchups_current_week.json: the published
 * track record and the team records read that file and cover the regular season only (#506).
 *
 * The live number (owner decision, 2026-12-30): shown in regulation with PLAYOFF_REG_NOTE,
 * hidden in overtime with PLAYOFF_OT_TEXT in its place. To drop the note once the number has
 * been checked on playoff games, delete PLAYOFF_REG_NOTE and the places that render it.
 */
import type { LiveTrackedGame } from '@/components/live/LiveToday';
import type { PostseasonDataset, PostseasonGame, PostseasonRound } from '@/lib/postseason/types';
import { forecastPick } from '@/lib/postseason/view';
import { REGULATION_PERIODS } from './liveClock';

export const PLAYOFF_REG_NOTE =
  'Playoff game: this live number has only been checked on regular-season games.';
export const PLAYOFF_OT_TEXT =
  'No live win probability in playoff overtime. Playoff overtime has different rules, and the number has not been checked on them.';
/** A playoff final never enters season totals, so it does not borrow the regular-season wording. */
export const PLAYOFF_FINAL_UNPUBLISHED_LABEL = 'Final, not yet in the published results';
export const NEUTRAL_SITE_LABEL = 'Neutral site';

export interface PlayoffInfo {
  /** The round as postseason.json names it, e.g. "Wild Card". */
  roundLabel: string;
  neutralSite: boolean;
}

/** The Super Bowl is always at a neutral site, whatever the schedule row says. */
export function isNeutralSite(game: Pick<PostseasonGame, 'neutral_site'>, roundCode: string): boolean {
  return game.neutral_site || roundCode === 'SB';
}

/** Playoff overtime has no live number. Regular-season games are never affected. */
export function hidesLiveNumber(playoff: PlayoffInfo | null | undefined, period: number): boolean {
  return !!playoff && period > REGULATION_PERIODS;
}

/** The round being played: the first with an unfinished game, else the last with any game. */
export function currentRound(post: PostseasonDataset | null | undefined): PostseasonRound | null {
  const rounds = (post?.rounds ?? []).filter((r) => r.games.length > 0);
  return rounds.find((r) => r.games.some((g) => g.state !== 'final')) ?? rounds.at(-1) ?? null;
}

/** Playoff games with an ESPN id, in the shape the live surfaces follow. */
export function playoffTrackedGames(
  post: PostseasonDataset | null | undefined,
  eventIds: Record<string, string>,
): LiveTrackedGame[] {
  return (post?.rounds ?? []).flatMap((round) =>
    round.games
      .filter((g) => eventIds[g.game_id])
      .map((g) => ({
        game_id: g.game_id,
        event_id: eventIds[g.game_id],
        game_date: g.gameday,
        home_team: g.home.team,
        away_team: g.away.team,
        // postseason.json publishes a probability only; the live code derives the margin from it.
        predicted_margin: null,
        predicted_home_win_prob: g.forecast?.home_win_probability ?? null,
        predicted_winner: g.forecast?.kind === 'pregame' ? (forecastPick(g)?.team ?? null) : null,
        is_completed: g.state === 'final',
        playoff: { roundLabel: round.label, neutralSite: isNeutralSite(g, round.code) },
      })),
  );
}
