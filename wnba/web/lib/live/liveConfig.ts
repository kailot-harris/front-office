/**
 * Site-level live switch (front-office#350). Every live view reads this before it polls ESPN.
 *
 * The file lives at the site root (/front-office/live-config.json), outside this app's basePath,
 * so one commit turns live scores off for every sport and the landing page. A missing or invalid
 * file means OFF (fail away from ESPN). NEXT_PUBLIC_LIVE_CONFIG_URL overrides the URL for local
 * development and previews.
 */
import { BUDGET, loadLiveConfig, type LiveConfig } from '@/components/fo-shared/liveBudget';

export const DEFAULT_LIVE_CONFIG_URL = '/front-office/live-config.json';

export function liveConfigUrl(): string {
  const override = process.env.NEXT_PUBLIC_LIVE_CONFIG_URL;
  return override && override.length > 0 ? override : DEFAULT_LIVE_CONFIG_URL;
}

let override: LiveConfig | null = null;
let cached: { at: number; promise: Promise<LiveConfig> } | null = null;

/** Tests: use this config instead of fetching one (null restores fetching). */
export function setLiveConfigOverride(config: LiveConfig | null): void {
  override = config;
  cached = null;
}

/** The current config, re-read at most every BUDGET.configRefreshMs (10 min). */
export function getLiveConfig(nowMs: number = Date.now()): Promise<LiveConfig> {
  if (override) return Promise.resolve(override);
  if (!cached || nowMs - cached.at >= BUDGET.configRefreshMs) {
    cached = { at: nowMs, promise: loadLiveConfig(liveConfigUrl()) };
  }
  return cached.promise;
}
