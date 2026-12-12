/**
 * Which of the four live-card states a game is in (front-office#351):
 *
 *   1. scheduled        published data only (ESPN has the game as not started, or no feed yet)
 *   2. live             ESPN score, period and clock, status and last play
 *   3. final-unpublished ESPN's final score, graded on screen, labelled "Final, not yet in season totals"
 *   4. published        the committed data has the result and takes over completely
 *
 * Grading follows tools/refresh_live_results.R: the committed pick (the side the committed
 * projected_margin favours, see pickFromMargin) against ESPN's winner. Nothing is re-derived from
 * current ratings, so there is no hindsight grading. A tie or a game with no committed projection
 * gets no mark.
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
  predicted_winner?: string | null;
}

export interface CardState {
  phase: CardPhase;
  /** Only set for final-unpublished; a published game is graded by the committed data itself. */
  grade: CardGrade;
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

/** The committed pick, as refresh_live_results.R reads it: projected_margin > 0 is the home team. */
export function pickFromMargin(margin: number | null | undefined, home: string, away: string): string | null {
  if (typeof margin !== 'number' || !Number.isFinite(margin) || margin === 0) return null;
  return margin > 0 ? home : away;
}
