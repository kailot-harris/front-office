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
import { FoThemeSwitcher } from '@/components/FoThemeSwitcher';
import { getMetadata } from '@/lib/data';
import { HubTabBar } from '@/components/fo-shared/HubTabs';
import { SiteSearchHeader } from '@/components/fo-shared/SiteSearch';
import { SPORT_CONFIG } from '@/lib/foSportConfig';

// Link previews (Discord, X, iMessage) need absolute URLs. metadataBase supplies
// the origin; BASE_PATH supplies /front-office/wnba, because Next's basePath does
// not rewrite hand-written paths like the image below. No canonical or og:url is
// set here: this layout wraps every route, and both would point them all at home.
const SOCIAL_TITLE = 'WNBA Analytics: Projections, Play Style & Postseason';
const SOCIAL_DESCRIPTION =
  'Season projections for all 15 WNBA teams with RAPM-based player models, shot charts, coaching impact, the 2026 bracket and a weekly off-season monitor.';
const SOCIAL_IMAGE = `${BASE_PATH}/social/og-card.png`;

export const metadata: Metadata = {
  metadataBase: new URL('https://kailot-harris.github.io'),
  // Issue #122: a route-level `export const metadata` without its own
  // `title` falls back to this template rather than silently inheriting the
  // bare default string, so every route's <title> stays distinct in browser
  // tabs, search results, and link previews.
  title: {
    template: '%s | WNBA Front Office',
    default: 'WNBA Season-Long Projections',
  },
  // Issue #135: trimmed from 205 characters (measured in this worktree) to
  // stay under the ~155-160 char search-snippet limit, while still leading
  // with what a visitor can do here and preserving the original's meaning.
  description:
    'Explore WNBA season projections for all 15 teams: RAPM player ratings, play style profiles, bracket simulations, and calibration diagnostics.',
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

// Issue #135: no `viewport.themeColor` meant mobile browser chrome (the
// address bar / status bar tint on Android Chrome, PWA splash background)
// didn't match the app at all. Light and dark follow prefers-color-scheme until the
// visitor picks one in the footer; these match the default theme's (Marquee)
// --fo-surface, like the landing page.
export const viewport: Viewport = {
  colorScheme: 'light dark',
  themeColor: [
    { media: '(prefers-color-scheme: light)', color: 'oklch(0.97 0.0039 48)' },
    { media: '(prefers-color-scheme: dark)', color: 'oklch(0.16 0.0056 48)' },
  ],
};

export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const { generated_at } = getMetadata();
  return (
    // The visitor's stored settings are put on <html> before first paint by fo-settings.js
    // below, so React must not warn that <html> differs from the server HTML.
    <html lang="en" data-site="wnba" className={`${GeistSans.variable} ${GeistMono.variable}`} suppressHydrationWarning>
      <head>
        {/* The settings store (window.foSettings). It must block: async, defer or next/script would
            let the defaults flash. The export puts the theme CSS, whose colors it reads, before it. */}
        {/* eslint-disable-next-line @next/next/no-sync-scripts */}
        <script src={`${BASE_PATH}/fo/fo-settings.js`} />
        {/* Self-hosted theme fonts; a file downloads only when the visitor's theme uses it. */}
        <link rel="stylesheet" href={`${BASE_PATH}/fo/fonts/fonts.css`} />
        <link rel="stylesheet" href={`${BASE_PATH}/fo/fonts/themes/themes.css`} />
      </head>
      <body
        className={`font-sans bg-surface text-slate-100 min-h-screen flex flex-col md:flex-row antialiased selection:bg-accent-600 selection:text-white`}
      >
        {/* Issue #136: keyboard/screen-reader users had no way to bypass the
            sidebar nav on every single page. Visually hidden until focused
            (first Tab press), then jumps straight to <main>. */}
        <a
          href="#main-content"
          className="sr-only focus:not-sr-only focus:fixed focus:top-2 focus:left-2 focus:z-[100] focus:px-4 focus:py-2 focus:rounded-lg focus:bg-accent-600 focus:text-white focus:text-sm focus:font-semibold focus:shadow-xl"
        >
          Skip to main content
        </a>
        <Sidebar generatedAt={generated_at} />
        <div className="flex-1 flex flex-col min-w-0 overflow-x-hidden">
          {/* App header with the shared site search (front-office#318); the index is fetched from the
              site root (PAGES_BASE_PATH), not this app's /wnba basePath. */}
          <SiteSearchHeader sport="wnba" siteBase={process.env.PAGES_BASE_PATH ?? ''} />
          <SwitchArrivalNote current="wnba" />
          <main id="main-content" tabIndex={-1} className="flex-1 pb-10">
            {/* Hub tab bar above each page's h1 (front-office#270); hidden outside multi-tab hubs. */}
            <HubTabBar config={SPORT_CONFIG} className="max-w-7xl mx-auto w-full px-4 sm:px-6 lg:px-8 pt-6 -mb-4" />
            {children}
          </main>
          <footer className="border-t border-slate-800 bg-surface-raised/50 py-8 text-center text-xs text-slate-400 font-sans">
            <div className="max-w-7xl mx-auto px-4 mb-6 flex flex-col sm:flex-row items-center justify-between gap-2">
              <span>WNBA Analytics — pipeline-driven season projections</span>
              <span>Standings &bull; RAPM &bull; Play Style & Projections &bull; Postseason</span>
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
