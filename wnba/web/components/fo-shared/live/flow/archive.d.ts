// Types for archive.js (front-office#429). Keep in step with the JS file.

export declare const FLOW_SCHEMA_VERSION: 2;
export declare const FLOW_SCHEMA_VERSIONS: readonly [1, 2];
export type FlowSport = 'nba' | 'nfl' | 'wnba' | 'mlb';
export declare const FLOW_SPORTS: readonly FlowSport[];
export declare function isArchiveFileName(name: string): boolean;

export interface FlowTeam {
  id: string;
  abbr: string;
  name: string;
  score: number;
}

export interface FlowPlay {
  order: number;
  period: number;
  /** Game clock left in the period, in seconds (0 for sports without a clock). */
  clockSec: number;
  wallclock: string | null;
  homeScore: number;
  awayScore: number;
  side: 'home' | 'away' | null;
  type: string;
  /** Play description; null when the feed had none. */
  text: string | null;
  scoring: boolean;
  athleteIds: string[];
  /** Home win probability after the play (0..1), fixed at archive time; null without pre-game inputs. */
  homeWp: number | null;
  /** Sport-only detail, under the archive's own sport name. */
  nba?: Record<string, unknown>;
  nfl?: Record<string, unknown>;
  wnba?: Record<string, unknown>;
  mlb?: Record<string, unknown>;
}

/** Pre-game inputs the model used (all null when the game had none). Version 1: { margin, sigma }. */
export type FlowWpInputs = { margin?: number | null; sigma?: number | null } & Record<string, number | null>;

interface FlowArchiveBase {
  sport: FlowSport;
  gameId: string;
  season: number;
  date: string;
  generatedAt: string;
  /** The wording version (playText.js PLAY_TEXT_VERSION) when the site wrote every play's text; absent when `text` is the feed's. */
  textVersion?: number;
  status: 'final';
  home: FlowTeam;
  away: FlowTeam;
  periods: number;
  wpInputs: FlowWpInputs;
  plays: FlowPlay[];
}
export interface FlowArchiveV1 extends FlowArchiveBase {
  schemaVersion: 1;
}
export interface FlowArchiveV2 extends FlowArchiveBase {
  schemaVersion: 2;
  /** Version of the win-probability model that wrote homeWp. */
  modelVersion: string;
}
export type FlowArchive = FlowArchiveV1 | FlowArchiveV2;

export declare function hasWpInputs(wpInputs: unknown): boolean;
export declare function archiveProblems(a: unknown): string[];
export declare function parseArchive(raw: unknown): { ok: true; archive: FlowArchive } | { ok: false; error: string; problems: string[] };
export declare function archiveModelVersion(a: FlowArchive): string | null;
