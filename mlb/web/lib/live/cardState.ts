/**
 * Which of the four live-card states an MLB game is in (front-office#351):
 *
 *   1. scheduled         published data only (ESPN has the game as not started, or no feed yet)
 *   2. live              ESPN score, inning and half, outs, status and last play
 *   3. final-unpublished ESPN's final score, graded on screen, labelled "Final, not yet in season totals"
 *   4. published         the committed data has the result and takes over completely
 *
 * Grading follows tools/refresh_live_results.R exactly. That script grades a game on the
 * landing digest with ld_hit(home_win_prob, home_score, away_score, status), whose pick is
 * ld_predicted_winner(): the side the COMMITTED home_win_prob favours, none at exactly 0.5 or
 * when there is no probability. committedPick() is that rule, read from the committed
 * matchups/week-NN.json row; ESPN's winner is then compared with it. Nothing is re-derived from
 * current ratings, so there is no hindsight grading. MLB has no ties; a tied or missing score, a
 * game ESPN has not completed (postponed, suspended) or a game with no committed probability gets
 * no mark.
 *
 * MLB's committed rows are keyed by MLB Stats API game_pk, not ESPN event id, so live games are
 * matched to committed ones by scoreboard date and teams (matchLiveGames below).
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
  /** The pick to grade, from committedPick (null = no mark). */
  predicted_winner?: string | null;
}

export interface CardState {
  phase: CardPhase;
  /** Only set for final-unpublished; a published game is graded by the committed data itself. */
  grade: CardGrade;
}

/** The fields of a committed matchups row that decide the pick. */
export interface CommittedPickFields {
  home_team: string;
  away_team: string;
  home_win_prob?: number | null;
}

/**
 * The committed pick, as refresh_live_results.R / export_landing_digest.R ld_predicted_winner()
 * derive it from the committed home_win_prob: home above 0.5, away below, none at 0.5 or when
 * there is no probability.
 */
export function committedPick(row: CommittedPickFields): string | null {
  const p = row.home_win_prob;
  if (typeof p !== 'number' || !Number.isFinite(p) || p === 0.5) return null;
  return p > 0.5 ? row.home_team : row.away_team;
}

/**
 * Raw MLB statuses that void a game (export_landing_digest.R LD_VOID_PATTERN). Such games are
 * not tracked live: a postponed game's makeup is a new row in the published data.
 */
const VOID_STATUS = /^(Postponed|Cancelled|Canceled|Suspended)/i;
export const isVoidStatus = (status: string | null | undefined) => VOID_STATUS.test(status ?? '');

export function cardState(committed: CommittedGame, live: LiveGame | null | undefined): CardState {
  if (committed.is_completed) return { phase: 'published', grade: null };
  if (!live || live.state === 'pre') return { phase: 'scheduled', grade: null };
  if (live.state === 'in') return { phase: 'live', grade: null };
  // 'post' but not completed (postponed, cancelled, suspended): no final, so published data only.
  if (!live.completed) return { phase: 'scheduled', grade: null };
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

/** A committed game the live layer looks for on ESPN's scoreboard. */
export interface TrackedGame {
  /** game_pk, as a string. */
  game_id: string;
  /** YYYY-MM-DD */
  game_date: string;
  home_team: string;
  away_team: string;
}

const key = (date: string, home: string, away: string) => `${date}|${away.toUpperCase()}@${home.toUpperCase()}`;

/**
 * Pairs ESPN games with committed ones by scoreboard date and teams. A doubleheader (two
 * committed games or two ESPN games with the same date and teams) is left unmatched, because
 * nothing in either payload says which game is which; those cards keep the published data.
 *
 * @param espn ESPN games with the ISO date of the scoreboard they came from.
 * @returns ESPN game per committed game_id.
 */
export function matchLiveGames(
  tracked: readonly TrackedGame[],
  espn: ReadonlyArray<{ date: string; game: LiveGame }>,
): Record<string, LiveGame> {
  const byKey = new Map<string, LiveGame[]>();
  for (const { date, game } of espn) {
    const k = key(date, game.home.abbr, game.away.abbr);
    const list = byKey.get(k) ?? [];
    if (!list.some((g) => g.eventId === game.eventId)) list.push(game);
    byKey.set(k, list);
  }
  const committedCount = new Map<string, number>();
  for (const t of tracked) {
    const k = key(t.game_date, t.home_team, t.away_team);
    committedCount.set(k, (committedCount.get(k) ?? 0) + 1);
  }
  const out: Record<string, LiveGame> = {};
  for (const t of tracked) {
    const k = key(t.game_date, t.home_team, t.away_team);
    const found = byKey.get(k);
    if (found && found.length === 1 && committedCount.get(k) === 1) out[t.game_id] = found[0];
  }
  return out;
}
