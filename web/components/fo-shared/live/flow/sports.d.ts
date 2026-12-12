// Types for sports.js and sports.json (front-office#429). Keep in step with the JS file.

export interface SportEntry {
  modelPresent: boolean;
  archivesPresent: boolean;
  matchCheckPassed: boolean;
  issue?: string;
}
export interface SportList {
  schema_version: 1;
  sports: Record<string, SportEntry>;
}
export declare const FLAGS: readonly ['modelPresent', 'archivesPresent', 'matchCheckPassed'];
export declare function sportListProblems(list: unknown): string[];
export declare function replayReady(list: SportList | null | undefined, sport: string): boolean;
export declare function readySports(list: SportList | null | undefined): string[];
