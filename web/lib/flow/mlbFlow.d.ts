// Types for mlbFlow.js (front-office#434). Keep in step with the JS file.
import type { FeedGame, ArchiveRows, FlowGame, SportFlowAdapter, SportWpModel } from '../../components/fo-shared/live/flow/contracts';
import type { FlowPlay } from '../../components/fo-shared/live/flow/archive';
import type { GamePhase, Half } from '../../components/fo-shared/live/wp/mlbLiveWp';
import type { LiveGame } from '../live/espnAdapter';

export declare const SPORT: 'mlb';
export declare const REGULATION_INNINGS: number;
export declare const STATSAPI: string;
export declare const GAME_TYPES: readonly string[];
export declare const POSTSEASON_TYPES: readonly string[];
export declare function scheduleUrl(date: string, base?: string): string;
export declare function feedUrl(gamePk: string | number, base?: string): string;
export declare function scheduleDate(iso: string): string;

/** One model input: the game state before the next plate appearance. */
export interface MlbWpInput {
  state: GamePhase;
  pregameHomeProb: number | null;
  inning?: number | null;
  half?: Half | null;
  outs?: number | null;
  bases?: number | null;
  lead: number;
  postseason: boolean;
}

/** The archive play's MLB block: the half, and the outs and runners after the play. */
export interface MlbPlayBlock {
  half: Half;
  outs: number;
  bases: number;
}

export declare function listGames(date: string, fetchJson: (url: string) => Promise<unknown>, base?: string): Promise<{ ok: true; games: (FeedGame & { gameType: string | null })[] } | { ok: false; error: string }>;
export declare function rowsFromFeed(feed: unknown, generatedAt: string): { ok: true; rows: ArchiveRows & { gameType: string | null } } | { ok: false; error: string };
export declare function modelInputs(game: FlowGame): MlbWpInput[];
export declare function liveInput(o: { game: LiveGame; pregameHomeWp: number | null; postseason?: boolean }): MlbWpInput;
export declare function gameSec(p: FlowPlay): number;
export declare function burstOf(p: FlowPlay): number;
export declare function createMlbWpModel(raw: unknown): SportWpModel<MlbWpInput>;
export declare function pregameLookup(rows: readonly { game_id?: unknown; home_win_probability?: unknown }[] | null | undefined): Map<string, number>;
export declare function createMlbAdapter(o?: { pregame?: Map<string, number>; base?: string }): SportFlowAdapter<MlbWpInput, { game: LiveGame; pregameHomeWp: number | null; postseason?: boolean }> & {
  gameTypes: Map<string, string | null>;
};
