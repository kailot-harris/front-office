/**
 * URL state for the rotation page's game panel: ?game=<ESPN id>&tab=<tab>.
 * An unknown game means the season view; a bad tab means the game flow tab.
 * Other params (the ranked list's stat/min/sort/show) and the hash are kept.
 */
export const GAME_PANEL_TABS = ['flow', 'box', 'efficiency', 'context', 'model'] as const;
export type GamePanelTab = (typeof GAME_PANEL_TABS)[number];
export const DEFAULT_GAME_PANEL_TAB: GamePanelTab = 'flow';

export interface GamePanelState {
  /** Selected game id, or null for the season view. */
  game: string | null;
  tab: GamePanelTab;
}

interface ParamsLike {
  get(name: string): string | null;
}

export function parseGamePanelState(params: ParamsLike | null | undefined, gameIds: readonly string[]): GamePanelState {
  const rawGame = params?.get('game') ?? null;
  const rawTab = params?.get('tab') ?? null;
  const game = rawGame !== null && gameIds.includes(rawGame) ? rawGame : null;
  const tab = (GAME_PANEL_TABS as readonly string[]).includes(rawTab ?? '') ? (rawTab as GamePanelTab) : DEFAULT_GAME_PANEL_TAB;
  return { game, tab };
}

/** Query string (no leading "?") for `state`, keeping every other param in `search`. */
export function gamePanelQuery(search: string, state: GamePanelState): string {
  const q = new URLSearchParams(search);
  if (state.game) {
    q.set('game', state.game);
    q.set('tab', state.tab);
  } else {
    q.delete('game');
    q.delete('tab');
  }
  return q.toString();
}

/** Write `state` to the address bar without navigation, keeping the deployed basePath and the hash. */
export function writeGamePanelState(state: GamePanelState): void {
  if (typeof window === 'undefined') return;
  const q = gamePanelQuery(window.location.search, state);
  // window.location.pathname keeps the deployed basePath (/front-office/nba);
  // Next's usePathname() leaves it out, which would rewrite the URL to a 404.
  const path = window.location.pathname;
  window.history.replaceState(window.history.state, '', `${path}${q ? `?${q}` : ''}${window.location.hash}`);
}
