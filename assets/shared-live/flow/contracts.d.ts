// Types for contracts.js (front-office#429): the two things a sport supplies. Keep in step with the JS file.
import type { FlowArchive, FlowPlay, FlowSport, FlowTeam, FlowWpInputs } from './archive.js';

/** A sport's win-probability model. */
export interface SportWpModel<Input = unknown> {
  sport: FlowSport;
  /** Written into every archive as modelVersion. */
  version: string;
  /** Home win probability for one input; null when an input it needs is missing. */
  homeWp(input: Input): number | null;
}

/** A game as the feed lists it on a schedule date. */
export interface FeedGame {
  gameId: string;
  startTime: string;
  final: boolean;
  /** Postponed, cancelled or suspended: dropped from the producer's state. */
  calledOff: boolean;
  /** Periods past regulation so far (0 in regulation). */
  otPeriods: number;
}

/** What buildArchive returns: the archive without homeWp, modelVersion or wpInputs (the shared producer adds them). */
export interface ArchiveRows {
  gameId: string;
  season: number;
  date: string;
  generatedAt: string;
  home: FlowTeam;
  away: FlowTeam;
  plays: Omit<FlowPlay, 'order' | 'homeWp'>[];
  /**
   * Only with the adapter's `siteText` on: the provider's sentence for each play (string or
   * null), kept out of the rows. The producer checks the site text against it in memory and
   * hands it to the private store; it is never written to the archive.
   */
  providerText?: Array<string | null>;
}

/** The part of a game modelInputs reads: archive-shaped. */
export type FlowGame = Pick<FlowArchive, 'home' | 'away' | 'wpInputs' | 'plays'>;

/** A sport's data adapter. */
export interface SportFlowAdapter<Input = unknown, LiveState = unknown> {
  sport: FlowSport;
  regulationPeriods: number;
  /** The calendar date the feed files a game under (YYYY-MM-DD). */
  scheduleDate(iso: string): string;
  // play-by-play -> archive rows
  listGames(date: string, fetchJson: (url: string) => Promise<unknown>): Promise<{ ok: true; games: FeedGame[] } | { ok: false; error: string }>;
  buildArchive(gameId: string, o: { fetchJson: (url: string) => Promise<unknown>; generatedAt: string }): Promise<{ ok: true; rows: ArchiveRows } | { ok: false; error: string }>;
  // game state -> model inputs
  wpInputsFor(gameId: string): FlowWpInputs | null;
  modelInputs(game: FlowGame): Input[];
  liveInput(state: LiveState): Input;
  // replay and chart
  gameSec(play: FlowPlay): number;
  burstOf(play: FlowPlay): number;
  /** Site-written play text (NBA_analytics#590): off unless true. When true, the rows carry no provider sentence. */
  siteText?: boolean;
}

export declare const MODEL_KEYS: readonly string[];
export declare const ADAPTER_FUNCTIONS: readonly string[];
export declare function modelProblems(m: unknown): string[];
export declare function adapterProblems(a: unknown, only?: readonly string[]): string[];
export declare function playHomeWps(game: FlowGame, adapter: Pick<SportFlowAdapter, 'sport' | 'modelInputs'>, model: Pick<SportWpModel, 'homeWp'>): number[] | null;
