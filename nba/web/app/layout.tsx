import fs from 'fs';
import path from 'path';
import type { Metadata, Viewport } from 'next';
import Script from 'next/script';
import { GeistSans, GeistMono } from 'geist/font';
// Shared tokens first, then the Front Office themes over them (both copied from the
// aggregator: design-tokens.css by hand, the fo-* files by scripts/sync-fo-theme.mjs),
// so globals.css and Tailwind can build on the --fo-* variables.
import './design-tokens.css';
import './fo-themes.css';
import './globals.css';
import './fo-site.css';
import { BASE_PATH } from '@/lib/basePath';
import { Sidebar } from '@/components/Sidebar';
import { SwitchArrivalNote } from '@/components/SportSwitcher';
import { FoThemeSwitcher, FO_HEAD_SCRIPT } from '@/components/FoThemeSwitcher';
import { getDiagnostics, getMatchupsData, getMetadata } from '@/lib/data';
import type { LiveWallCountGame } from '@/components/live/useLiveWallCount';

// Link previews (Discord, X, iMessage) need absolute URLs. metadataBase supplies
// the origin; BASE_PATH supplies /front-office/nba, because Next's basePath does
// not rewrite hand-written paths like the image below. No canonical or og:url is
// set here: this layout wraps every route, and both would point them all at home.
const SOCIAL_TITLE = 'NBA Analytics: Projections, Payroll & Cap, Playoff Simulator';
const SOCIAL_DESCRIPTION =
  'Season simulations for all 30 NBA teams and 330 rotation players, with cap and apron sheets, shot charts, a clutch index and a playoff series simulator.';
const SOCIAL_IMAGE = `${BASE_PATH}/social/og-card.png`;

export const metadata: Metadata = {
  metadataBase: new URL('https://kailot-harris.github.io'),
  title: {
    template: '%s | NBA Front Office',
    default: 'NBA Season-Long Projections | 1,000-Season Monte Carlo',
  },
  description:
    'Explore season simulations for all 30 NBA teams and 330 players, with cap/apron sheets, shot charts, and a playoff series simulator.',
  openGraph: {
    type: 'website',
    siteName: 'Front Office',
    title: SOCIAL_TITLE,
    description: SOCIAL_DESCRIPTION,
    images: [{ url: SOCIAL_IMAGE, width: 1200, height: 630, alt: SOCIAL_TITLE }],
  },
  twitter: {
    card: 'summary_large_image',
    title: SOCIAL_TITLE,
    description: SOCIAL_DESCRIPTION,
    images: [SOCIAL_IMAGE],
  },
};

// Light and dark follow prefers-color-scheme until the visitor picks one in the footer.
// These match the default theme's (Marquee) --fo-surface, like the landing page.
export const viewport: Viewport = {
  themeColor: [
    { media: '(prefers-color-scheme: light)', color: 'oklch(0.97 0.0039 48)' },
    { media: '(prefers-color-scheme: dark)', color: 'oklch(0.16 0.0056 48)' },
  ],
};

// season_state from the published landing digest; undefined when the file or
// field is missing, which gives the plain shared nav order (lib/navOrder.ts).
function getSeasonState(): string | undefined {
  try {
    const raw = fs.readFileSync(
      path.join(process.cwd(), 'public', 'data', 'landing_digest.json'),
      'utf-8',
    );
    const value = (JSON.parse(raw) as { season_state?: unknown }).season_state;
    return typeof value === 'string' ? value : undefined;
  } catch {
    return undefined;
  }
}

/**
 * Tracked games within a couple of days of this build, for the sidebar's Live wall count
 * badge (#395). Narrow on purpose: the nav ships on every page, so it carries a handful of
 * ids rather than the whole season. The badge needs only the id and the date; the client
 * keeps the ones dated today (ET) and asks the scoreboard about those.
 */
const LIVE_NAV_WINDOW_DAYS = 2;

function getLiveWallGames(): LiveWallCountGame[] {
  try {
    const now = Date.now();
    return getMatchupsData()
      .matchups.filter(
        (g) =>
          !g.is_completed &&
          g.has_projection &&
          Math.abs(Date.parse(`${g.game_date}T12:00:00Z`) - now) <= LIVE_NAV_WINDOW_DAYS * 86_400_000,
      )
      .map((g) => ({ game_id: g.game_id, game_date: g.game_date }));
  } catch {
    return [];
  }
}

export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const { generated_at } = getMetadata();
  const { brierScore } = getDiagnostics();
  const seasonState = getSeasonState();
  return (
    // data-theme, data-mode, data-icons and data-motion are set before first paint by
    // FO_HEAD_SCRIPT, so React must not warn that <html> differs from the server HTML.
    <html lang="en" data-site="nba" className={`${GeistSans.variable} ${GeistMono.variable}`} suppressHydrationWarning>
      <head>
        <script dangerouslySetInnerHTML={{ __html: FO_HEAD_SCRIPT }} />
        {/* Self-hosted theme fonts; a file downloads only when the visitor's theme uses it. */}
        <link rel="stylesheet" href={`${BASE_PATH}/fo/fonts/fonts.css`} />
        <link rel="stylesheet" href={`${BASE_PATH}/fo/fonts/themes/themes.css`} />
      </head>
      <body
        className={`font-sans bg-surface text-slate-100 min-h-screen flex flex-col md:flex-row antialiased selection:bg-accent-600 selection:text-white`}
      >
        <a
          href="#main-content"
          className="sr-only focus:not-sr-only focus:absolute focus:top-2 focus:left-2 focus:z-50 focus:rounded focus:bg-accent-600 focus:px-3 focus:py-2 focus:text-sm focus:text-white"
        >
          Skip to content
        </a>
        <Sidebar
          generatedAt={generated_at}
          brierScore={brierScore}
          seasonState={seasonState}
          liveWallGames={getLiveWallGames()}
        />
        <div className="flex-1 flex flex-col min-w-0 overflow-x-hidden">
          <SwitchArrivalNote current="nba" />
          <main id="main-content" className="flex-1 pb-10">{children}</main>
          <footer className="border-t border-slate-800 bg-surface-raised/50 py-8 text-center text-xs text-slate-500 font-sans">
            <div className="max-w-7xl mx-auto px-4 mb-6 flex flex-col sm:flex-row items-center justify-between gap-2">
              <span>NBA Season-Long Projections System • 1,000 Monte Carlo Simulations</span>
              <span>4 Model Variants (Bottom-Up, RAPM, Fatigue, Embeddings) + Ensemble</span>
            </div>
            <FoThemeSwitcher />
          </footer>
        </div>
        <Script src={`${BASE_PATH}/fo/fo-switcher.js`} strategy="afterInteractive" />
        <Script src={`${BASE_PATH}/fo/fo-cosmos.js`} strategy="afterInteractive" />
      </body>
    </html>
  );
}
