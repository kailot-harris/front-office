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
export declare function assembleArchive(
  rows: ArchiveRows,
  wpInputs: FlowWpInputs | null,
  adapter: SportFlowAdapter,
  model: SportWpModel,
): { ok: true; archive: FlowArchive } | { ok: false; error: string };
export declare function runProducer(o: ProducerOptions): Promise<ProducerSummary>;
