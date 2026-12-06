/**
 * Deep link into the live companion: `matchups/?live=<game_id>` opens that game's detail
 * (Game flow first) on the "live" panel. The landing page's Today list links here for games
 * in progress. The param is read once and removed, so it applies only to the opening visit.
 */
export const LIVE_PARAM = 'live';

/** The game id requested by `?live=`, or null when absent or blank. */
export function liveParamId(href: string): string | null {
  try {
    const v = new URL(href).searchParams.get(LIVE_PARAM);
    return v && v.trim() ? v.trim() : null;
  } catch {
    return null;
  }
}

/** `href` without the `?live=` param. */
export function withoutLiveParam(href: string): string {
  const url = new URL(href);
  url.searchParams.delete(LIVE_PARAM);
  return url.toString();
}

/** Reads `?live=` from the current URL and removes it from history. Browser only. */
export function consumeLiveParam(): string | null {
  if (typeof window === 'undefined') return null;
  const id = liveParamId(window.location.href);
  if (id) window.history.replaceState(window.history.state, '', withoutLiveParam(window.location.href));
  return id;
}

/**
 * The in-app href that opens a game's live detail on /matchups. `trailingSlash`
 * is on in next.config.mjs, so the slash before the query is deliberate; Next's
 * Link adds the sport basePath.
 */
export function liveHref(gameId: string): string {
  return `/matchups/?${LIVE_PARAM}=${encodeURIComponent(gameId)}`;
}
