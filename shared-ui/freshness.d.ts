// Types for freshness.js (front-office#267). Keep in step with the JS file.

/** Hours after which in-season data counts as stale (front-office#411's limit). */
export declare const STALE_AFTER_HOURS: number;

/** The latest generated_at / generatedAt among the payloads (array payloads: each row). */
export declare function payloadGeneratedAt(...payloads: unknown[]): string | null;

/** 'YYYY-MM-DD HH:MM UTC', 'YYYY-MM-DD' for a date-only value, or null. */
export declare function formatUpdatedStamp(generatedAt: string | null | undefined): string | null;

export declare function isOffseason(seasonState: string | null | undefined): boolean;

export interface FreshnessArgs {
  generatedAt: string | null | undefined;
  nowMs?: number;
  /** The sport's landing_digest.json season_state; 'offseason' is never stale. */
  seasonState?: string | null;
  maxAgeHours?: number;
}

export declare function freshnessState(args: FreshnessArgs): { ageHours: number | null; stale: boolean };

export declare function describeAge(ageHours: number | null | undefined): string | null;

export declare function staleNote(ageHours: number | null | undefined): string | null;
