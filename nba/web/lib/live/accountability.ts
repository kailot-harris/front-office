/**
 * Public model accountability summary for the NBA in-game companion (NBA_analytics#353).
 *
 * Counts ONLY logged pre-game projections (projection_basis === 'logged_model_margin'
 * or 'margin_from_logged_win_prob') from the #350 start date onward so bad stretches
 * are shown publicly and unlogged backfills are never mixed into live accuracy.
 */

export interface AccountabilityGameInput {
  game_id: string;
  game_date: string;
  home_team: string;
  away_team: string;
  is_completed: boolean;
  projection_basis: string | null;
  predicted_winner: string | null;
  predicted_home_win_prob: number | null;
  actual_winner: string | null;
  prediction_correct: boolean | null;
}

export interface AccountabilityUpset {
  gameId: string;
  gameDate: string;
  winner: string;
  loser: string;
  winnerPregameProb: number;
  magnitude: number;
}

export interface AccountabilitySummary {
  sinceDate: string;
  graded: number;
  correct: number;
  accuracyPct: number | null;
  brierScore: number | null;
  upsetCount: number;
  biggestUpset: AccountabilityUpset | null;
}

const LOGGED_BASES = new Set(['logged_model_margin', 'margin_from_logged_win_prob']);

export function isLoggedProjectionBasis(basis: string | null | undefined): boolean {
  return basis != null && LOGGED_BASES.has(basis);
}

export function computeAccountability(
  games: readonly AccountabilityGameInput[],
  sinceDate: string,
): AccountabilitySummary {
  let graded = 0;
  let correct = 0;
  let brierSum = 0;
  let brierN = 0;
  let upsetCount = 0;
  let biggestUpset: AccountabilityUpset | null = null;

  for (const g of games) {
    if (!g.is_completed) continue;
    if (!isLoggedProjectionBasis(g.projection_basis)) continue;
    if (sinceDate && g.game_date < sinceDate) continue;
    if (!g.actual_winner || !g.predicted_winner) continue;

    graded += 1;
    const isCorrect =
      g.prediction_correct !== null ? g.prediction_correct : g.actual_winner === g.predicted_winner;
    if (isCorrect) correct += 1;

    const pHome = g.predicted_home_win_prob;
    if (pHome != null && Number.isFinite(pHome) && pHome > 0 && pHome < 1) {
      const yHome = g.actual_winner === g.home_team ? 1 : 0;
      brierSum += (pHome - yHome) ** 2;
      brierN += 1;

      const winnerProb = yHome === 1 ? pHome : 1 - pHome;
      if (winnerProb < 0.5) {
        upsetCount += 1;
        const magnitude = Math.round((0.5 - winnerProb) * 1000) / 1000;
        if (!biggestUpset || magnitude > biggestUpset.magnitude) {
          biggestUpset = {
            gameId: g.game_id,
            gameDate: g.game_date,
            winner: g.actual_winner,
            loser: yHome === 1 ? g.away_team : g.home_team,
            winnerPregameProb: winnerProb,
            magnitude,
          };
        }
      }
    }
  }

  return {
    sinceDate,
    graded,
    correct,
    accuracyPct: graded > 0 ? Math.round((correct / graded) * 1000) / 10 : null,
    brierScore: brierN > 0 ? Math.round((brierSum / brierN) * 10000) / 10000 : null,
    upsetCount,
    biggestUpset,
  };
}
