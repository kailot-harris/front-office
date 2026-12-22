// Types for producer.js (front-office#429). Keep in step with the JS file.
import type { FlowArchive, FlowWpInputs } from './archive.js';
import type { ArchiveRows, SportFlowAdapter, SportWpModel } from './contracts.js';
import type { FlowGameState, FlowMedians } from './gate.js';

export interface FlowState {
  schemaVersion: 1;
  medians: FlowMedians;
  games: Record<string, FlowGameState>;
}
export interface FlowStore {
  readState(): FlowState | null;
  writeState(state: FlowState): void;
  listArchives(): FlowArchive[];
  hasArchive(gameId: string): boolean;
  writeArchive(gameId: string, archive: FlowArchive): void;
  /**
   * Needed only when the adapter's `siteText` is on and the rows bring provider sentences: keeps
   * the provider's rows (the archive with the provider's sentence as `text`) in the sport's
   * private, untracked store, layout `<store>/<sport>/flow-raw/<gameId>.json` as
   * tools/check_own_words.mjs reads it. The location comes from the sport's configuration,
   * never a path in a repo. Throw on failure: the game is then not archived.
   */
  writeProviderRows?(gameId: string, rows: FlowArchive): void;
}
export interface ProducerOptions {
  adapter: SportFlowAdapter;
  model: SportWpModel;
  store: FlowStore;
  now: Date;
  /** YYYY-MM-DD dates to sweep (backfill); null = the gated default run. */
  dates: string[] | null;
  dryRun?: boolean;
  fetchJson: (url: string) => Promise<unknown>;
  delayMs?: number;
  sleep?: (ms: number) => Promise<void>;
}
export interface ProducerSummary {
  sport: string;
  modelVersion: string;
  mode: 'gated' | 'backfill';
  dryRun: boolean;
  now: string;
  dates: string[];
  listsFetched: number;
  newFiles: number;
  written: string[];
  skippedExisting: number;
  pending: number;
  due: string[];
  errors: string[];
  noWpInputs: string[];
  medians: FlowMedians;
}

export declare const STATE_SCHEMA_VERSION: 1;
export declare const STATE_KEEP_DAYS: number;
export declare function emptyState(): FlowState;
export declare function datesBetween(from: string, to: string): string[];
export declare function siteTextOn(adapter: Pick<SportFlowAdapter, 'siteText'> | null | undefined): boolean;
/**
 * With the adapter's `siteText` off (the default) the result is exactly as before
 * NBA_analytics#590. With it on, `providerRows` is the provider's rows for the private store,
 * or null when the adapter gave no provider sentence.
 */
export declare function assembleArchive(
  rows: ArchiveRows,
  wpInputs: FlowWpInputs | null,
  adapter: SportFlowAdapter,
  model: SportWpModel,
): { ok: true; archive: FlowArchive; providerRows?: FlowArchive | null } | { ok: false; error: string };
export declare function runProducer(o: ProducerOptions): Promise<ProducerSummary>;
