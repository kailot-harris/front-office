/**
 * Shared hub navigation types (front-office spec 2026-12-08, decisions 1-3 and 10).
 *
 * SYNCED FILE: the source is front-office/fo-shared-ui/ and each sport repo holds a
 * byte-identical copy in web/components/fo-shared/, written by
 * front-office/scripts/sync-fo-shared-ui.mjs. Never edit a copy in a sport repo:
 * change the source, then re-run the sync. tests/unit/foShared.test.ts fails on drift.
 *
 * Per-sport values (hub contents, sport colour) live outside this folder, in each
 * sport's web/lib/foSportConfig.ts.
 */

/** Key into the active Front Office icon set (lib/fo-icon-sets/set*.json). */
export type HubIconKey = string;

/** One page inside a hub. Every existing page keeps its URL. */
export interface HubTab {
  /** Tab label, as shown in the tab bar. */
  label: string;
  /** Route relative to the sport's basePath, e.g. "/players". */
  href: string;
  /** Other routes that mark this tab active (methodology sub-pages, legacy URLs). */
  matches?: string[];
}

/** One sidebar entry. The hub link goes to its first tab. */
export interface Hub {
  id: 'today' | 'standings-playoffs' | 'players' | 'roster-payroll' | 'model';
  /** Hub name shown in the sidebar, with no badges or descriptions. */
  label: string;
  /** Icon of the hub's first page, used in the collapsed sidebar strip. */
  icon: HubIconKey;
  /** At least one tab. A hub with one tab shows no tab bar. */
  tabs: HubTab[];
}

/** The per-sport part of the shared UI. */
export interface HubConfig {
  sport: 'mlb' | 'nba' | 'nfl' | 'wnba';
  /** CSS colour value for the sport accent, e.g. "var(--fo-accent)". */
  sportColor: string;
  /** The sport's home page (Standings lives there). */
  homeHref: string;
  hubs: Hub[];
}

/** The hub (and tab) whose routes contain `pathname`, or null. */
export function findActiveHub(
  config: HubConfig,
  pathname: string,
): { hub: Hub; tab: HubTab } | null {
  const norm = (p: string) => (p.length > 1 ? p.replace(/\/+$/, '') : p);
  const path = norm(pathname);
  for (const hub of config.hubs) {
    for (const tab of hub.tabs) {
      const routes = [tab.href, ...(tab.matches ?? [])].map(norm);
      if (routes.some((r) => path === r || (r !== '/' && path.startsWith(r + '/')))) {
        return { hub, tab };
      }
    }
  }
  return null;
}
