/**
 * Win-probability inputs for the game-flow archive (NBA_analytics#371): the same inputs
 * the live companion reads, so each archived play's homeWp equals what the live game
 * detail panel showed for it.
 *   - sigma and the possession term from web/public/data/live_params.json (R export;
 *     never a literal here), as lib/data.ts getLiveParams reads them;
 *   - the pre-game margin from the game's row in matchups_slates.json, through
 *     the shared pregameMargin (components/fo-shared/live/wp/nbaLiveWp), as app/matchups/page.tsx and LiveTonight do;
 *   - when the slate has no usable row for a game, the pre-game prediction logged for it
 *     (flow/_predictions.json, tools/export_flow_predictions.R; NBA_analytics#386), through
 *     the same pregameMargin. The current slate always wins.
 * A game with neither gets null inputs; nothing is substituted.
 */
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { z } from 'zod';
import { pregameMargin, type PregameInput } from '@/components/fo-shared/live/wp/nbaLiveWp';
import type { PossessionParams } from '@/lib/live/possession';

export interface ArchiveWpContext {
  sigma: number;
  /** live_params.json model_version (null when the file has none); recorded in each archive's modelVersion. */
  modelVersion: string | null;
  possession: PossessionParams;
  /** Pre-game inputs by ESPN game id (games with a projection only). */
  pregame: ReadonlyMap<string, PregameInput>;
  /** Fallback: logged pre-game predictions by ESPN game id (flow/_predictions.json). */
  logged: ReadonlyMap<string, PregameInput>;
}

export type WpInputSource = 'slate' | 'prediction_log';

/** Inputs for one game, or null when it has no usable pre-game projection. */
export interface GameWpInputs {
  margin: number;
  sigma: number;
  possession: PossessionParams;
  /** Which input supplied the margin (not stored in the archive). */
  source?: WpInputSource;
}

const LiveParamsSchema = z.object({
  model_version: z.union([z.string(), z.number()]).transform(String).nullable().optional(),
  win_probability: z.object({
    margin_sigma: z.number().finite().positive(),
    points_per_possession: z.number().finite().positive(),
    offensive_rebound_rate: z.number().finite().min(0).max(1),
  }),
});

const MatchupsSchema = z.object({
  matchups: z.array(
    z.object({
      game_id: z.union([z.string(), z.number()]).transform(String),
      has_projection: z.boolean().optional(),
      predicted_margin: z.number().nullable().optional(),
      predicted_home_win_prob: z.number().nullable().optional(),
    }),
  ),
});

const LoggedPredictionsSchema = z.object({
  predictions: z.array(
    z.object({
      game_id: z.union([z.string(), z.number()]).transform(String),
      predicted_margin: z.number().nullable(),
      predicted_home_win_prob: z.number().nullable(),
      logged_at: z.string(),
    }),
  ),
});

/** File (under the flow directory) holding the logged pre-game predictions. */
export const LOGGED_PREDICTIONS_FILE = '_predictions.json';

export function parseWpContext(liveParamsRaw: unknown, matchupsRaw: unknown, predictionsRaw?: unknown): ArchiveWpContext {
  const parsed = LiveParamsSchema.parse(liveParamsRaw);
  const lp = parsed.win_probability;
  const pregame = new Map<string, PregameInput>();
  for (const g of MatchupsSchema.parse(matchupsRaw).matchups) {
    if (g.has_projection === false) continue;
    pregame.set(g.game_id, { predicted_margin: g.predicted_margin ?? null, predicted_home_win_prob: g.predicted_home_win_prob ?? null });
  }
  return {
    sigma: lp.margin_sigma,
    modelVersion: parsed.model_version ?? null,
    possession: { pointsPerPossession: lp.points_per_possession, offensiveReboundRate: lp.offensive_rebound_rate },
    pregame,
    logged: parseLoggedPredictions(predictionsRaw),
  };
}

function parseLoggedPredictions(raw: unknown): Map<string, PregameInput> {
  const logged = new Map<string, PregameInput>();
  if (raw == null) return logged;
  for (const g of LoggedPredictionsSchema.parse(raw).predictions) {
    logged.set(g.game_id, { predicted_margin: g.predicted_margin, predicted_home_win_prob: g.predicted_home_win_prob });
  }
  return logged;
}

/**
 * Read live_params.json and matchups_slates.json from the published data directory (null if
 * either is absent), plus flow/_predictions.json when present.
 */
export function loadWpContext(dataDir: string): ArchiveWpContext | null {
  const lp = path.join(dataDir, 'live_params.json');
  const ms = path.join(dataDir, 'matchups_slates.json');
  if (!existsSync(lp) || !existsSync(ms)) return null;
  const pr = path.join(dataDir, 'flow', LOGGED_PREDICTIONS_FILE);
  const predictions = existsSync(pr) ? JSON.parse(readFileSync(pr, 'utf8')) : undefined;
  return parseWpContext(JSON.parse(readFileSync(lp, 'utf8')), JSON.parse(readFileSync(ms, 'utf8')), predictions);
}

/** The game's inputs: its slate row first, else its logged pre-game prediction, else null. */
export function wpInputsFor(ctx: ArchiveWpContext | null, gameId: string): GameWpInputs | null {
  if (!ctx) return null;
  for (const [source, map] of [['slate', ctx.pregame], ['prediction_log', ctx.logged]] as const) {
    const g = map.get(gameId);
    const pm = g ? pregameMargin(g, ctx.sigma) : null;
    if (pm) return { margin: pm.margin, sigma: ctx.sigma, possession: ctx.possession, source };
  }
  return null;
}
