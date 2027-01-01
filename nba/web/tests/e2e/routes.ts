import fs from 'node:fs';
import path from 'node:path';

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
    title: 'Play Style',
    heading: 'Play Style',
    dataMarkers: ['15-D Manifold Embedding', 'most similar players this season'],
    expectsSearch: true,
  },
  {
    path: '/defense',
    title: 'Defensive Versatility',
    heading: 'Defensive Versatility',
    dataMarkers: ['Defensive Versatility', 'Rim Protection Architecture'],
    expectsSearch: true,
  },
  {
    path: '/clutch',
    title: 'True Clutch',
    heading: 'Late-Game Shot Creation',
    dataMarkers: ['Leverage Index', 'Late-Game Shot Creation'],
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
    dataMarkers: ['use the logged slate model', 'Primary 4-Model Ensemble Blend'],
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
    path: '/change',
    title: 'Change',
    heading: 'Change',
    dataMarkers: ['Season 20'],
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
    path: '/postseason',
    title: 'NBA Postseason',
    heading: 'Postseason',
    dataMarkers: ['ESPN schedule and results via hoopR'],
    expectsSearch: false,
  },
  {
    path: '/diagnostics',
    title: 'Modeling Diagnostics & Calibration',
    heading: 'Modeling Diagnostics',
    dataMarkers: ['The record in one line', 'graded pre-game forecasts'],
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
    dataMarkers: ['Rim shot share shift', 'Screen Navigation'],
    expectsSearch: false,
  },
  {
    // One team page (front-office#286); team-pages.spec.ts checks every team.
    path: '/teams/BOS',
    title: 'Boston Celtics: Team Page',
    heading: 'Boston Celtics',
    dataMarkers: ['Standing and projection', 'Schedule and results'],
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

// ------------------------------------------------------------ PR tiering ------
// front-office#306. On a pull request CI sets E2E_SCOPE=core, and the browser
// smoke and axe specs cover CORE_ROUTE_PATHS plus every route whose web/app
// files the PR changed (E2E_CHANGED_APP_PATHS). Anywhere else - a manual
// dispatch, the nightly schedule, a local `npm test` - the scope is full and
// they cover every route. routes-200.spec.ts always requests every page in
// ALL_PAGE_PATHS, so on a PR each route still has at least one test that loads it.

/** Landing, the five most-used pages, the methodology index and one methodology page. */
export const CORE_ROUTE_PATHS: string[] = [
  '/',
  '/players',
  '/matchups',
  '/momentum',
  '/playoffs',
  '/offseason',
  '/methodology',
  '/matchups/methodology',
];

/**
 * Pages the app exports that are not in ROUTES (they have their own specs) or
 * are redirects. ROUTE_PATHS plus these is every page.tsx under web/app;
 * routes-200.spec.ts fails if a new page is in neither list.
 */
export const OTHER_PAGE_PATHS: string[] = [
  '/teams',
  '/hot-players',
  '/gallery',
  '/clutch/methodology',
  '/players/leaders/methodology',
  '/rotations',
  '/rotations/methodology',
  '/rotations/nyk',
  '/teams/BOS/report',
];

export const ALL_PAGE_PATHS: string[] = [...ROUTE_PATHS, ...OTHER_PAGE_PATHS];

export type E2eScope = 'core' | 'full';

/** The two variables CI sets; a plain object in tests. */
export type ScopeEnv = Record<string, string | undefined>;

export function e2eScope(env: ScopeEnv = process.env): E2eScope {
  return env.E2E_SCOPE === 'core' ? 'core' : 'full';
}

const WEB_ROOT = path.resolve(__dirname, '../..');
const IMPORT_EXTS = ['', '.ts', '.tsx', '.js', '.jsx', '.mjs', '.css', '.json', '/index.ts', '/index.tsx', '/index.js', '/index.jsx'];
const IMPORT_RE = /(?:from|import)\s+['"]([^'"]+)['"]|(?:import|require)\s*\(\s*['"]([^'"]+)['"]\s*\)|@import\s+['"]([^'"]+)['"]/g;
const ROOT_CONFIG_RE = /^web\/(next\.config\.|package(-lock)?\.json$|tsconfig\.json$|tailwind\.config\.|postcss\.config\.)/;

let cachedReverseImports: Map<string, string[]> | null = null;

function resolveWebImport(fromAbs: string, spec: string): string | null {
  let base: string;
  if (spec.startsWith('@/')) base = path.join(WEB_ROOT, spec.slice(2));
  else if (spec.startsWith('.')) base = path.resolve(path.dirname(fromAbs), spec);
  else return null;

  for (const ext of IMPORT_EXTS) {
    const candidate = base + ext;
    try {
      if (fs.existsSync(candidate) && fs.statSync(candidate).isFile()) {
        return `web/${path.relative(WEB_ROOT, candidate).replace(/\\/g, '/')}`;
      }
    } catch {
      // Ignore unreadable paths.
    }
  }
  return null;
}

function listAppSourceFiles(dir: string, out: string[] = []): string[] {
  if (!fs.existsSync(dir)) return out;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) listAppSourceFiles(full, out);
    else if (/\.(ts|tsx|js|jsx)$/.test(entry.name)) out.push(full);
  }
  return out;
}

function buildReverseImportMap(): Map<string, string[]> {
  if (cachedReverseImports) return cachedReverseImports;
  const reverse = new Map<string, string[]>();
  const directCache = new Map<string, string[]>();

  const directImports = (repoRel: string): string[] => {
    const hit = directCache.get(repoRel);
    if (hit) return hit;
    const abs = path.join(WEB_ROOT, repoRel.slice('web/'.length));
    let src = '';
    try {
      src = fs.readFileSync(abs, 'utf8');
    } catch {
      directCache.set(repoRel, []);
      return [];
    }
    const deps: string[] = [];
    IMPORT_RE.lastIndex = 0;
    let m: RegExpExecArray | null;
    while ((m = IMPORT_RE.exec(src)) !== null) {
      const spec = m[1] ?? m[2] ?? m[3];
      if (!spec) continue;
      const resolved = resolveWebImport(abs, spec);
      if (resolved) deps.push(resolved);
    }
    directCache.set(repoRel, deps);
    return deps;
  };

  for (const absApp of listAppSourceFiles(path.join(WEB_ROOT, 'app'))) {
    const appRel = `web/${path.relative(WEB_ROOT, absApp).replace(/\\/g, '/')}`;
    const visited = new Set<string>([appRel]);
    const queue = [appRel];
    while (queue.length > 0) {
      const cur = queue.pop()!;
      for (const dep of directImports(cur)) {
        if (visited.has(dep)) continue;
        visited.add(dep);
        queue.push(dep);
        const list = reverse.get(dep);
        if (list) list.push(appRel);
        else reverse.set(dep, [appRel]);
      }
    }
  }

  cachedReverseImports = reverse;
  return reverse;
}

/**
 * Routes touched by a set of changed paths (repo-relative, any separator).
 * A file in web/app/<dir>/... affects the route at /<dir>, routes nested under
 * it (a shared layout) and the route it is nested in (colocated components).
 * A file directly in web/app other than page.tsx (the root layout, global CSS,
 * the error page), a shared fo-shared file, or a root web config/package file
 * affects every route, so it returns `all`.
 * Files under web/components or web/lib are traced back to every web/app file
 * that transitively imports them (NBA_analytics#541).
 */
export function routesForChangedPaths(changed: string[], routes: string[]): string[] | 'all' {
  const effectiveAppPaths: string[] = [];
  let reverseMap: Map<string, string[]> | null = null;

  for (const raw of changed) {
    const p = raw.trim().replace(/\\/g, '/');
    if (!p) continue;
    if (ROOT_CONFIG_RE.test(p)) return 'all';
    if (p.startsWith('web/components/fo-shared/') && !p.endsWith('.md')) return 'all';
    if (p.startsWith('web/app/')) {
      effectiveAppPaths.push(p);
      continue;
    }
    if (p.startsWith('web/') && !p.startsWith('web/tests/') && !p.startsWith('web/public/')) {
      reverseMap ??= buildReverseImportMap();
      const importers = reverseMap.get(p);
      if (importers) effectiveAppPaths.push(...importers);
    }
  }

  const hit = new Set<string>();
  for (const p of effectiveAppPaths) {
    const rel = p.slice('web/app/'.length);
    const slash = rel.lastIndexOf('/');
    if (slash === -1) {
      if (rel === 'page.tsx') hit.add('/');
      else return 'all';
      continue;
    }
    const dir = `/${rel.slice(0, slash)}`;
    for (const r of routes) {
      if (r === '/') continue;
      if (dir === r || dir.startsWith(`${r}/`) || r.startsWith(`${dir}/`)) hit.add(r);
    }
  }
  return routes.filter((r) => hit.has(r));
}

/**
 * The routes the browser specs visit in this run: every one of `routes` in
 * full scope; on a PR, the core ones plus the ones the PR changed.
 */
export function routesInScope(routes: string[], env: ScopeEnv = process.env): string[] {
  if (e2eScope(env) === 'full') return routes;
  const changed = (env.E2E_CHANGED_APP_PATHS ?? '').split(/\s+/).filter(Boolean);
  const touched = routesForChangedPaths(changed, routes);
  if (touched === 'all') return routes;
  const keep = new Set([...CORE_ROUTE_PATHS, ...touched]);
  return routes.filter((r) => keep.has(r));
}

// ------------------------------------------------------ full-tier checks ------
// front-office#306, second pass. A few checks repeat a full axe pass on a very
// large page in another UI state (a score view, an open tooltip, an open panel
// section). On /players one such pass takes 40-50 s, and these checks were a
// third of the PR Playwright time. On a pull request they run only when the PR
// changes their route's web/app files or their own spec file; the push to main,
// the nightly run, a dispatch and a local run always include them. The base
// axe pass on the same route (axe.spec.ts, light and dark) still runs on
// every PR.

/**
 * The pull-request tier (front-office#306): these specs run on every pull
 * request. They load every route (smoke, routes-200), run axe on the key
 * pages, and check the shared layout, nav and interactions.
 */
export const PR_TIER_SPECS: string[] = [
  'smoke.spec.ts',
  'routes-200.spec.ts',
  'axe.spec.ts',
  'a11y-and-assets.spec.ts',
  'layout.spec.ts',
  'interactions.spec.ts',
  'hubs.spec.ts',
  'sport-switcher.spec.ts',
  'standard-scores.spec.ts',
  // The freshness line on the five core pages, with axe on its stale state.
  'data-freshness.spec.ts',
  // The settings store runs on every page, before first paint (NBA_analytics#652).
  'settings-store.spec.ts',
  // The shared footer is on every page (NBA_analytics#645).
  'site-footer.spec.ts',
];

/**
 * Feature specs and the routes whose code they test. On a pull request a
 * feature spec runs only when the pull request changes one of these routes
 * under web/app, the spec itself or a shared e2e file; otherwise it waits for
 * the full tier (push to main, nightly, or a dispatch run on the branch).
 * Every spec in tests/e2e must be in PR_TIER_SPECS or here; a unit test checks.
 */
export const FEATURE_SPEC_ROUTES: Record<string, string[]> = {
  // Score-view switcher on Clutch and Defense, with an axe pass per view
  // (front-office#383): same kind as players-standard-scores.spec.ts.
  'clutch-defense-score-view.spec.ts': ['/clutch', '/defense'],
  'detail-panel.spec.ts': ['/matchups'],
  'leader-methodology.spec.ts': ['/players'],
  'league-leaders.spec.ts': ['/players'],
  'live-cards.spec.ts': ['/matchups', '/live-wall'],
  'live-wp-sparkline.spec.ts': ['/matchups', '/coaches'],
  'mobile.spec.ts': ['/', '/players', '/shots'],
  'momentum-clutch.spec.ts': ['/momentum', '/teams'],
  'momentum-layout.spec.ts': ['/momentum'],
  'momentum-methodology.spec.ts': ['/momentum'],
  'momentum-schedule.spec.ts': ['/momentum'],
  'momentum-shot-quality.spec.ts': ['/momentum'],
  'my-teams.spec.ts': ['/', '/momentum', '/teams'],
  'team-report.spec.ts': ['/teams'],
  'player-panel.spec.ts': ['/players', '/matchups', '/rotations', '/teams'],
  'players-standard-scores.spec.ts': ['/players'],
  'rotations.spec.ts': ['/rotations', '/clutch'],
  'score-view.spec.ts': ['/players'],
  // Header site search (front-office#318), on the pages the spec visits. It is
  // in the header of every page, so the push to main and the nightly cover it.
  'site-search.spec.ts': ['/', '/coaches'],
  'team-pages.spec.ts': ['/teams'],
  'team-shot-defence.spec.ts': ['/defense', '/teams'],
  'wpa.spec.ts': ['/players'],
};

/**
 * Feature specs this run leaves to the full tier: none in full scope; on a
 * pull request, those whose routes, spec file and shared e2e files are all
 * unchanged. A change to a shared e2e file (routes.ts, a fixture) or to a
 * file directly in web/app (root layout, global CSS) keeps every spec.
 */
export function specsDeferredToFullTier(env: ScopeEnv = process.env): string[] {
  if (e2eScope(env) === 'full') return [];
  const changed = (env.E2E_CHANGED_APP_PATHS ?? '').split(/\s+/).filter(Boolean).map((p) => p.replace(/\\/g, '/'));
  const e2eDir = 'web/tests/e2e/';
  const specs = Object.keys(FEATURE_SPEC_ROUTES);
  const sharedE2eChanged = changed.some(
    (p) => p === 'web/playwright.config.ts' || (p.startsWith(e2eDir) && !p.endsWith('.spec.ts')),
  );
  if (sharedE2eChanged) return [];
  return specs.filter((spec) => {
    if (changed.includes(`${e2eDir}${spec}`)) return false;
    const touched = routesForChangedPaths(changed, FEATURE_SPEC_ROUTES[spec]);
    return touched !== 'all' && touched.length === 0;
  });
}
