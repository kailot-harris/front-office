/**
 * NFL adapter for the shared "Why the model said this" block (front-office#320, WM-1).
 *
 * Source: the game's attribution entry, `waterfall.steps` (`key`, `label`, `points`,
 * `description`), from week_attribution/<season>_<week>.json (`games[]`, upcoming games) or the
 * same `explainability` object inside games/<id>.json (completed games). Points are home
 * perspective (positive pushes toward the home team) and add up to the projected margin.
 *
 * The rounding step (`step_rounding`, the decomposition residual) is left out: it is arithmetic,
 * not a reason. A step of 0 points pushes toward nobody and is left out too. Plain labels and
 * sentences below replace the file's labels (e.g. "Current-Season EPA" -> "This season's form");
 * a key this file does not know keeps the file's own label and description.
 */
import {
  orderReasonFactors,
  signedFactor,
  type ModelReasons,
} from '@/components/fo-shared/reasonShape';
import type { GameExplainabilityPayload } from './gameDetailTypes';

/** Steps that are arithmetic rather than reasons. */
export const NFL_REASON_SKIP = new Set(['step_rounding']);

/** Plain labels and sentences for the raw step keys (listed in the WM-1 pull request). */
export const NFL_REASON_TEXT: Record<string, { label: string; description: (home: string, away: string) => string }> = {
  step_current_epa: {
    label: 'This season’s form',
    description: (home, away) =>
      `How well ${home} and ${away} have played this season, play by play (expected points added per play).`,
  },
  step_prior_epa: {
    label: 'Last season’s level',
    description: () => 'Each team’s level from last season, pulled toward the league average.',
  },
  step_elo_diff: {
    label: 'Team rating (Elo)',
    description: () => 'A running team rating that goes up with every win and down with every loss.',
  },
  step_home_field: {
    label: 'Home field',
    description: (home) => `The usual edge for playing at home, here for ${home} (none at a neutral site).`,
  },
  step_qb_adjustment: {
    label: 'Starting quarterback',
    description: () => 'An adjustment when a team’s usual starting quarterback is out or back.',
  },
};

export interface NflModelReasonsInput {
  gameId: string;
  /** The fetched file's generated_at. */
  generatedAt: string | null;
  homeTeam: string;
  awayTeam: string;
  /** null when the game has no attribution entry. */
  explainability: Pick<GameExplainabilityPayload, 'waterfall'> | null | undefined;
}

/** The block's input for one NFL game, or null when the game has no attribution to show. */
export function nflModelReasons({ gameId, generatedAt, homeTeam, awayTeam, explainability }: NflModelReasonsInput): ModelReasons | null {
  const wf = explainability?.waterfall;
  if (!wf || !Array.isArray(wf.steps)) return null;
  const factors = orderReasonFactors(
    wf.steps
      .filter((s) => !NFL_REASON_SKIP.has(s.key))
      .map((s) => {
        const text = NFL_REASON_TEXT[s.key];
        return signedFactor(
          s.key,
          text?.label ?? s.label,
          s.points,
          text ? text.description(homeTeam, awayTeam) : s.description ?? '',
        );
      }),
  );
  const p = wf.home_win_prob;
  return {
    game_id: gameId,
    generated_at: generatedAt,
    home_team: homeTeam,
    away_team: awayTeam,
    home_win_probability: typeof p === 'number' && Number.isFinite(p) ? p : null,
    unit: 'points',
    factors,
  };
}
