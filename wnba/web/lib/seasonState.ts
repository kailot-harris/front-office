import digest from '@/public/data/landing_digest.json';

/**
 * This sport's season state, from the published landing_digest.json at build time
 * ('regular', 'postseason', 'offseason', ...). The shared freshness line uses it so
 * off-season data is never flagged stale (front-office#267, same rule as the
 * live-site freshness alert in front-office#411).
 */
export const SEASON_STATE: string | null =
  typeof (digest as { season_state?: unknown }).season_state === 'string'
    ? (digest as { season_state: string }).season_state
    : null;
