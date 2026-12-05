/**
 * Win-probability inputs for the game-flow archive (NBA_analytics#371): the same inputs
 * the live companion reads, so each archived play's homeWp equals what the live game
 * detail panel showed for it.
 *   - sigma and the possession term from web/public/data/live_params.json (R export;
 *     never a literal here), as lib/data.ts getLiveParams reads them;
 *   - the pre-game margin from the game's row in matchups_slates.json, through
 *     lib/live/liveWp.ts pregameMargin, as app/matchups/page.tsx and LiveTonight do.
 * A game with no projected row gets null inputs; nothing is substituted.
 */
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { z } from 'zod';
import { pregameMargin, type PregameInput } from '@/lib/live/liveWp';
import type { PossessionParams } from '@/lib/live/possession';

export interface ArchiveWpContext {
  sigma: number;
  possession: PossessionParams;
  /** Pre-game inputs by ESPN game id (games with a projection only). */
  pregame: ReadonlyMap<string, PregameInput>;
}

/** Inputs for one game, or null when it has no usable pre-game projection. */
export interface GameWpInputs {
  margin: number;
  sigma: number;
  possession: PossessionParams;
}

const LiveParamsSchema = z.object({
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

export function parseWpContext(liveParamsRaw: unknown, matchupsRaw: unknown): ArchiveWpContext {
  const lp = LiveParamsSchema.parse(liveParamsRaw).win_probability;
  const pregame = new Map<string, PregameInput>();
  for (const g of MatchupsSchema.parse(matchupsRaw).matchups) {
    if (g.has_projection === false) continue;
    pregame.set(g.game_id, { predicted_margin: g.predicted_margin ?? null, predicted_home_win_prob: g.predicted_home_win_prob ?? null });
  }
  return {
    sigma: lp.margin_sigma,
    possession: { pointsPerPossession: lp.points_per_possession, offensiveReboundRate: lp.offensive_rebound_rate },
    pregame,
  };
}

/** Read live_params.json and matchups_slates.json from the published data directory; null if either is absent. */
export function loadWpContext(dataDir: string): ArchiveWpContext | null {
  const lp = path.join(dataDir, 'live_params.json');
  const ms = path.join(dataDir, 'matchups_slates.json');
  if (!existsSync(lp) || !existsSync(ms)) return null;
  return parseWpContext(JSON.parse(readFileSync(lp, 'utf8')), JSON.parse(readFileSync(ms, 'utf8')));
}

export function wpInputsFor(ctx: ArchiveWpContext | null, gameId: string): GameWpInputs | null {
  if (!ctx) return null;
  const g = ctx.pregame.get(gameId);
  const pm = g ? pregameMargin(g, ctx.sigma) : null;
  return pm ? { margin: pm.margin, sigma: ctx.sigma, possession: ctx.possession } : null;
}
