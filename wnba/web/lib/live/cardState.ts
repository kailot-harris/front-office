/**
 * Which of the four live-card states a game is in (front-office#351):
 *
 *   1. scheduled         published data only (ESPN has the game as not started, or no feed yet)
 *   2. live              ESPN score, period and clock, status
 *   3. final-unpublished ESPN's final score, graded on screen, labelled "Final, not yet in season totals"
 *   4. published         the committed data has the result and takes over completely
 *
 * Grading follows tools/refresh_live_results.R exactly: the committed `predicted_winner` against
 * ESPN's winner, and only for a game the script would grade, i.e. one with a logged prediction
 * (`has_logged_prediction`, or basis `logged_model` / `logged_model_prob_only`). A
 * `team_rating_differential` projection is never graded, so it gets no mark here either (see
 * committedPick). Nothing is re-derived from current ratings, so there is no hindsight grading.
 * A tie or a game with no committed pick gets no mark.
 */
import { gradePick } from '@/components/fo-shared/liveBudget';
import type { LiveGame } from './espnAdapter';

export const FINAL_UNPUBLISHED_LABEL = 'Final, not yet in season totals';

export type CardPhase = 'scheduled' | 'live' | 'final-unpublished' | 'published';
export type CardGrade = 'correct' | 'incorrect' | null;

export interface CommittedGame {
  home_team: string;
  away_team: string;
  is_completed?: boolean;
  /** The pick to grade, already filtered through committedPick (null = no mark). */
  predicted_winner?: string | null;
}

export interface CardState {
  phase: CardPhase;
  /** Only set for final-unpublished; a published game is graded by the committed data itself. */
  grade: CardGrade;
}

/** The fields of a committed matchups_slates.json row that decide whether it is graded. */
export interface CommittedPickFields {
  predicted_winner?: string | null;
  has_logged_prediction?: boolean | null;
  projection_basis?: string | null;
}

/**
 * The committed pick refresh_live_results.R would grade, or null when it would not grade this
 * game. Mirrors its `can_grade` rule: a logged prediction, never a team_rating_differential basis.
 */
export function committedPick(row: CommittedPickFields): string | null {
  const basis = row.projection_basis ?? null;
  const canGrade =
    row.has_logged_prediction === true || basis === 'logged_model' || basis === 'logged_model_prob_only';
  if (!canGrade || basis === 'team_rating_differential') return null;
  const pick = row.predicted_winner;
  return typeof pick === 'string' && pick.length > 0 ? pick : null;
}

export function cardState(committed: CommittedGame, live: LiveGame | null | undefined): CardState {
  if (committed.is_completed) return { phase: 'published', grade: null };
  if (!live || live.state === 'pre') return { phase: 'scheduled', grade: null };
  if (live.state === 'in') return { phase: 'live', grade: null };
  const grade = gradePick(committed.predicted_winner ?? null, {
    state: 'post',
    homeScore: live.home.score,
    awayScore: live.away.score,
    homeAbbr: committed.home_team,
    awayAbbr: committed.away_team,
  });
  return { phase: 'final-unpublished', grade };
}

export function gradeText(grade: CardGrade): string | null {
  if (grade === 'correct') return 'Pick correct';
  if (grade === 'incorrect') return 'Pick incorrect';
  return null;
}
