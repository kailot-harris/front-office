/**
 * NBA on the shared flow layer (front-office#430, layer from front-office#429).
 *
 * The layer (components/fo-shared/live/flow) owns the archive format, the producer, the
 * gate and the replay stepping. NBA supplies only the two pieces the layer's contracts ask
 * for:
 *   - its win-probability model: the shared nbaLiveWp `liveHomeWp`, as a SportWpModel whose
 *     version is written into every archive (`modelVersion`, front-office#438 record 0003);
 *   - its data adapter: ESPN scoreboard and summary to archive rows (lib/flow/nbaArchive.ts),
 *     the pre-game inputs (lib/flow/wpInputs.ts: sigma and possession from live_params.json,
 *     margin from the slate, else flow/_predictions.json), and game state to model inputs
 *     (`nbaModelInputs`, possession-aware via lib/live/possession.ts), plus the replay's
 *     game time and 2-minute bursts (lib/flow/nbaReplay.ts).
 * The live view (lib/live/keyMoments.ts playWps) and the archive both get their numbers from
 * `nbaModelInputs` + `NBA_WP_MODEL.homeWp`, so the two cannot drift apart.
 */
import { parseArchive, type FlowArchive as SharedArchive, type FlowPlay as SharedPlay } from '@/components/fo-shared/live/flow/archive';
import type { SportFlowAdapter, SportWpModel, FeedGame, FlowGame } from '@/components/fo-shared/live/flow/contracts';
import { liveHomeWp, type WpInput } from '@/components/fo-shared/live/wp/nbaLiveWp';
import { possessionPoints, possessionStates, type PossessionParams, type Side } from '@/lib/live/possession';

/** NBA-only play detail: what the box-stat modules need that the shared fields lack. */
export type NbaPlayBlock = {
  /** Points on the play (ESPN scoreValue; 0 when not scoring). */
  points: number;
  /** ESPN shootingPlay: a field goal or free throw attempt. */
  shooting: boolean;
  /** ESPN pointsAttempted (3 = three-point attempt), when given. */
  pointsAttempted: number | null;
  /** Display names, parallel to athleteIds ('' when ESPN's box score has no name). */
  athleteNames: string[];
  /** Team side of each athlete, parallel to athleteIds, from ESPN's box score roster. */
  athleteSides: (Side | null)[];
};

/** A stored NBA play: the shared fields (NBA plays always have text) plus the `nba` block. */
export type FlowPlay = Omit<SharedPlay, 'text' | 'nba'> & { text: string; nba?: NbaPlayBlock };
/** A stored NBA flow archive (version 1 before the move, version 2 with modelVersion after). */
/** Per format version (Omit over the union would drop the schemaVersion / modelVersion pairing). */
type WithNbaPlays<A> = A extends unknown ? Omit<A, 'plays'> & { plays: FlowPlay[] } : never;
export type FlowArchive = WithNbaPlays<SharedArchive>;

/** Read a fetched or loaded file as an NBA flow archive: the shared format, sport nba, text on every play. */
export function parseNbaArchive(raw: unknown): { ok: true; archive: FlowArchive } | { ok: false; error: string } {
  const r = parseArchive(raw);
  if (!r.ok) return { ok: false, error: r.error };
  if (r.archive.sport !== 'nba') return { ok: false, error: `sport: ${r.archive.sport}, not nba` };
  const i = r.archive.plays.findIndex((p) => typeof p.text !== 'string');
  if (i >= 0) return { ok: false, error: `plays.${i}.text: not a string` };
  return { ok: true, archive: r.archive as FlowArchive };
}

/** Model version recorded in archives: the live_params.json model_version the inputs came from. */
export const nbaModelVersion = (liveParamsVersion: string | null | undefined) => `nbaLiveWp+live_params@${liveParamsVersion ?? 'unknown'}`;

/** The NBA win-probability model as the layer's SportWpModel. */
export function nbaWpModel(version: string): SportWpModel<WpInput> {
  return { sport: 'nba', version, homeWp: (input) => liveHomeWp(input) };
}

/** The model for live use, where no version is written anywhere. */
export const NBA_WP_MODEL = nbaWpModel(nbaModelVersion(null));

/** What one play contributes to the model input. */
export interface NbaInputPlay {
  type: string;
  side: Side | null;
  shooting: boolean;
  scoring: boolean;
  homeScore: number;
  awayScore: number;
  period: number;
  clockSec: number;
}

/**
 * Model input after each play, in the order given: score, clock, pre-game margin and sigma,
 * and (with possession parameters) the possession term for who has the ball after the play.
 * Without possession parameters the term is left out (score only), as on the scoreboard cards.
 */
export function nbaModelInputs(plays: readonly NbaInputPlay[], margin: number | null, sigma: number | null, possession: PossessionParams | null): WpInput[] {
  const states = possession ? possessionStates(plays) : null;
  return plays.map((p, i) => ({
    state: 'in',
    lead: p.homeScore - p.awayScore,
    period: p.period,
    clockSec: p.clockSec,
    margin,
    sigma,
    possessionPoints: states && possession ? possessionPoints(states[i], possession) : undefined,
  }));
}

/** Stored plays as model-input plays (the `nba` block carries shooting). */
export const archiveInputPlays = (plays: readonly FlowPlay[]): NbaInputPlay[] =>
  plays.map((p) => ({ type: p.type, side: p.side, shooting: p.nba?.shooting ?? false, scoring: p.scoring, homeScore: p.homeScore, awayScore: p.awayScore, period: p.period, clockSec: p.clockSec }));

/** Model inputs for an archive-shaped NBA game. */
export function archiveModelInputs(game: Pick<FlowArchive, 'wpInputs' | 'plays'>, possession: PossessionParams | null): WpInput[] {
  const margin = game.wpInputs.margin ?? null;
  const sigma = game.wpInputs.sigma ?? null;
  return nbaModelInputs(archiveInputPlays(game.plays), margin, sigma, possession);
}

/** The pieces of the adapter that are specific to one producer run (feed access, inputs). */
export interface NbaAdapterParts {
  scheduleDate: (iso: string) => string;
  listGames: SportFlowAdapter<WpInput>['listGames'];
  buildArchive: SportFlowAdapter<WpInput>['buildArchive'];
  wpInputsFor: (gameId: string) => { margin: number; sigma: number } | null;
  /** Possession parameters from live_params.json; null: score only. */
  possession: PossessionParams | null;
  gameSec: (p: Pick<FlowPlay, 'period' | 'clockSec'>) => number;
  burstOf: (p: Pick<FlowPlay, 'period' | 'clockSec'>) => number;
}

/** The NBA adapter, from its run-specific parts. */
export function nbaFlowAdapter(parts: NbaAdapterParts): SportFlowAdapter<WpInput, WpInput> {
  return {
    sport: 'nba',
    regulationPeriods: 4,
    scheduleDate: parts.scheduleDate,
    listGames: parts.listGames,
    buildArchive: parts.buildArchive,
    wpInputsFor: parts.wpInputsFor,
    modelInputs: (game: FlowGame) => archiveModelInputs(game as Pick<FlowArchive, 'wpInputs' | 'plays'>, parts.possession),
    liveInput: (state: WpInput) => state,
    gameSec: (p) => parts.gameSec(p),
    burstOf: (p) => parts.burstOf(p),
  };
}

export type { FeedGame };
