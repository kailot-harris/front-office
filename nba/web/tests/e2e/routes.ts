export interface RouteSpec {
  path: string;
  title: string;
  heading: string;
  dataMarkers: string[];
  expectsSearch: boolean;
}

export const ROUTES: RouteSpec[] = [
  {
    path: '/',
    title: 'Season Projections & Standings',
    heading: 'NBA Season Projections',
    dataMarkers: ['Projected wins and playoff chances', 'Total Simulated Games'],
    expectsSearch: false,
  },
  {
    path: '/offseason',
    title: 'Offseason Moves',
    heading: 'Offseason Moves',
    dataMarkers: ['Transaction Ledger', 'Franchise Winners'],
    expectsSearch: true,
  },
  {
    path: '/cap-sheet',
    title: 'CBA Cap Sheet',
    heading: 'CBA Salary Cap, Apron & Luxury Tax Architect',
    dataMarkers: ['Apron Thermometer', 'Second Apron'],
    expectsSearch: false,
  },
  {
    path: '/variants',
    title: 'Model Variants Breakout',
    heading: 'Model Variants Breakout',
    dataMarkers: ['Each model in the blend', 'Possession-Level RAPM'],
    expectsSearch: false,
  },
  {
    path: '/players',
    title: 'Player Ratings & Projections',
    heading: 'Player Ratings & Projections',
    dataMarkers: ['Active Rotation Pool', 'Statistical Outliers'],
    expectsSearch: true,
  },
  {
    path: '/player-dna',
    title: 'Player DNA',
    heading: 'Player DNA',
    dataMarkers: ['15-D Manifold Embedding', 'Nearest Current-Season Comparables'],
    expectsSearch: true,
  },
  {
    path: '/defense',
    title: 'Defensive Versatility',
    heading: 'Defensive Versatility',
    dataMarkers: ['Positional Versatility', 'Rim Protection Architecture'],
    expectsSearch: true,
  },
  {
    path: '/clutch',
    title: 'True Clutch',
    heading: 'Late-Game Shot Creation',
    dataMarkers: ['True Clutch & Leverage Creation Index', 'Late-Game Shot Creation'],
    expectsSearch: true,
  },
  {
    path: '/shots',
    title: 'Player Shot Charts',
    heading: 'Player Shot Charts & Hot Zones',
    dataMarkers: ['where each player scores', 'Select Player Telemetry'],
    expectsSearch: true,
  },
  {
    path: '/coaches',
    title: 'Coaching Staffs',
    heading: 'Coaching Staffs',
    dataMarkers: ['ATO Tactical Matrix', 'Coach Impact Rating'],
    expectsSearch: false,
  },
  {
    path: '/matchups',
    title: 'Matchups: Weekly Slates',
    heading: 'NBA Matchups',
    // Both markers are page-specific on purpose. The site nav renders every
    // page's label on every page, so "Matchups" alone would pass from any
    // route and prove nothing; the ribbon's ratings_source string comes from
    // matchups_slates.json itself, so it only appears once the dataset renders.
    // The full projection-basis note (with the ratings_source string) moved to
    // /matchups/methodology in the 2026-12 copy audit; that route checks it below.
    dataMarkers: ['games by week.', 'Two kinds of forecast appear here'],
    expectsSearch: true,
  },
  {
    path: '/matchups/methodology',
    title: 'Matchups Methodology',
    heading: 'Matchups: methodology',
    // ratings_source comes from matchups_slates.json, so this proves the dataset rendered.
    dataMarkers: ['Projection basis:', 'Primary 4-Model Ensemble Blend'],
    expectsSearch: false,
  },
  {
    path: '/live-wall',
    title: 'Live wall: every game in progress',
    heading: 'Live wall',
    // The wall holds only games in progress, so on a static export (and out of season)
    // there is no dataset row to look for. These two markers come from the page's own
    // lede, which states the ranking rule and the re-sort cadence the wall is built on.
    dataMarkers: ['Every game in progress, best game first', 're-sorts every 30 seconds'],
    expectsSearch: false,
  },
  {
    path: '/momentum',
    title: 'Momentum Board',
    heading: 'Momentum Board',
    dataMarkers: ['How this is calculated', 'Games in window'],
    expectsSearch: false,
  },
  {
    path: '/momentum/methodology',
    title: 'Momentum Board Methodology',
    heading: 'Momentum Board: methodology',
    // study.title and a measure name, both read from momentum_methodology.json.
    dataMarkers: ['NBA momentum measures study', 'Kalman slope'],
    expectsSearch: false,
  },
  {
    path: '/playoffs',
    title: '7-Game Playoff Series',
    heading: '7-Game Playoff Series Matchup Simulator',
    dataMarkers: ['simulated best-of-seven', '10,000 Sims / Run'],
    expectsSearch: false,
  },
  {
    path: '/diagnostics',
    title: 'Modeling Diagnostics & Calibration',
    heading: 'Modeling Diagnostics',
    dataMarkers: ['Empirical reliability curves', 'Brier score'],
    expectsSearch: false,
  },
  {
    path: '/methodology',
    title: 'Methodology',
    heading: 'Methodology',
    dataMarkers: ['Season simulation', '1,000-season Monte Carlo win distributions'],
    expectsSearch: false,
  },
  {
    path: '/diagnostics/methodology',
    title: 'Diagnostics Methodology',
    heading: 'Diagnostics: methodology',
    dataMarkers: ['Historical backtest', 'Back to Diagnostics'],
    expectsSearch: false,
  },
  {
    path: '/variants/methodology',
    title: 'Model Variants Methodology',
    heading: 'Model Variants: methodology',
    dataMarkers: ['Production Bottom-Up BPM', 'How variants are graded'],
    expectsSearch: false,
  },
  {
    path: '/defense/methodology',
    title: 'Defense Methodology',
    heading: 'Defense: methodology',
    dataMarkers: ['Rim Deterrence Index', 'Screen Navigation'],
    expectsSearch: false,
  },
  {
    path: '/coaches/methodology',
    title: 'Coaches Methodology',
    heading: 'Coaches: methodology',
    dataMarkers: ['not a measured coaching effect', 'roster-talent win projections'],
    expectsSearch: false,
  },
];

export const ROUTE_PATHS = ROUTES.map((r) => r.path);

export const IGNORED_CONSOLE_PATTERNS: RegExp[] = [
  /Download the React DevTools/i,
  /\[Fast Refresh\]/i,
  /favicon\.ico/i,
];

export function isRealConsoleError(text: string): boolean {
  return !IGNORED_CONSOLE_PATTERNS.some((p) => p.test(text));
}

/**
 * Next's client router speculatively prefetches the RSC payload (`?_rsc=`) of
 * every link on the page, then cancels the ones it decides it no longer needs.
 * Chrome reports each cancellation as a failed request with net::ERR_ABORTED,
 * which it is not — the router is working as designed and the target page still
 * loads. A dozen of these fire on pages carrying the full site nav.
 *
 * Narrow on purpose: only an abort, and only on a URL carrying the `_rsc`
 * marker. A prefetch that actually 404s arrives through the `response` handler
 * as a 4xx and still fails the test, which is the case that would mean a route
 * is missing from the export.
 */
export function isSpeculativePrefetchAbort(url: string, errorText?: string): boolean {
  return /[?&]_rsc=/.test(url) && (errorText ?? '').includes('net::ERR_ABORTED');
}
