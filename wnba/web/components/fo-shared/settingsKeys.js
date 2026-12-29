/**
 * Every browser-storage key the shared code uses: its default, and whether
 * foSettings.reset() clears it (NBA_analytics#643). This is the only place a key is declared.
 *
 * Framework-free ES module with no imports (like freshness.js). Types: settingsKeys.d.ts.
 *
 *   - assets/fo-settings.js (the store, window.foSettings) carries a copy of this list, written
 *     by tools/build_fo_settings.mjs. Run that after a change here.
 *   - tools/test_fo_settings.mjs scans the shared code and fails on a key missing from this list.
 *
 * Fields:
 *   default  what the store returns when nothing usable is stored. '' where "not set" has a
 *            meaning of its own (follow the system, medium, comfortable, on, 12-hour, ...).
 *   values   the values that may be stored; without it (and without min) any text may be.
 *   min, max a number kept inside this range.
 *   attr     the <html> attribute that carries the value; it is left off at the default.
 *   reset    cleared by foSettings.reset().
 *   external read and written by its own module, not through foSettings.get and set.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
export const SETTINGS_KEYS = {
  'fo-theme': {
    default: 'marquee',
    values: ['marquee', 'vermilion', 'terracotta', 'amberpress', 'verdant', 'lantern', 'current'],
    attr: 'data-theme',
    reset: true,
  },
  // '' follows the system's light or dark setting
  'fo-mode': { default: '', values: ['light', 'dark'], attr: 'data-mode', reset: true },
  'fo-motion': { default: '', values: ['off'], attr: 'data-motion', reset: true },
  // '' and 'on' are icon set 1, '2' is set 2, 'off' hides the icons
  'fo-icons': { default: '', values: ['on', '2', 'off'], attr: 'data-icons', reset: true },
  // kelvin; tints the neutral colors as inline styles on <html>
  'fo-temp': { default: 6500, min: 1000, max: 10000, reset: true },
  'fo:score-view': { default: 'raw', values: ['raw', 'percentile', 'z'], reset: true },
  'fo-text': { default: '', values: ['s', 'l'], attr: 'data-text', reset: true },
  'fo-density': { default: '', values: ['compact'], attr: 'data-density', reset: true },
  'fo-rg': { default: '', values: ['safe'], attr: 'data-rg', reset: true },
  'fo-live': { default: '', values: ['off'], reset: true },
  // '' is the visitor's own time zone
  'fo-tz': { default: '', values: ['et'], reset: true },
  // '' is the 12-hour clock
  'fo-clock': { default: '', values: ['24'], reset: true },
  'fo-hide-scores': { default: '', values: ['on'], attr: 'data-hide-scores', reset: true },
  // game ids whose hidden result was opened; not a preference, so reset keeps it
  'fo-revealed': { default: '', reset: false },

  // DetailPanel.tsx: the wide view of a detail panel
  'fo-detail-wide': { default: '', reset: true, external: true },
  // each sport's Sidebar.tsx
  'fo-sidebar-collapsed': { default: '', reset: true, external: true },
  // myTeams.ts and assets/fo-my-teams.js
  'fo-teams': { default: '', reset: false, external: true },
  // assets/landing/welcome.js: this browser has seen the landing page before
  'fo-visited': { default: '', reset: false, external: true },
  // live/wpHistory.js: sessionStorage, prefix of one key per game, gone with the tab
  'fo-wp-history': { default: '', reset: false, external: true },
};
