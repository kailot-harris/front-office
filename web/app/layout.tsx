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
import { getStandingsData } from '@/lib/data';
import { HubTabBar } from '@/components/fo-shared/HubTabs';
import { SiteSearchHeader } from '@/components/fo-shared/SiteSearch';
import { SPORT_CONFIG } from '@/lib/foSportConfig';

// Link previews (Discord, X, iMessage) need absolute URLs. metadataBase supplies
// the origin; BASE_PATH supplies /front-office/nfl, because Next's basePath does
// not rewrite hand-written paths like the image below. No canonical or og:url is
// set here: this layout wraps every route, and both would point them all at home.
const SOCIAL_TITLE = 'NFL Analytics: Season Projections & Playoff Simulator';
const SOCIAL_DESCRIPTION =
  '1,000-season Monte Carlo projections for all 32 NFL teams: weekly matchups, EPA efficiency, QB ratings, salary cap and a 14-team playoff machine.';
const SOCIAL_IMAGE = `${BASE_PATH}/social/og-card.png`;

export const metadata: Metadata = {
  metadataBase: new URL('https://kailot-harris.github.io'),
  title: {
    template: '%s | NFL Front Office',
    default: 'NFL Analytics & Season Projections | 1,000-Sim Monte Carlo',
  },
  description:
    '1,000-season Monte Carlo projections for all 32 NFL teams, weekly matchups, EPA/play efficiency, 14-team playoff machine, and model diagnostics.',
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

// #135: mobile browser chrome (address bar, task switcher card) matches the page.
// Light and dark follow prefers-color-scheme until the visitor picks one in the footer.
// These match the default theme's (Marquee) --fo-surface, like the landing page.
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
  const { generated_at } = getStandingsData();
  return (
    // The visitor's stored settings are put on <html> before first paint by fo-settings.js
    // below, so React must not warn that <html> differs from the server HTML.
    <html lang="en" data-site="nfl" className={`${GeistSans.variable} ${GeistMono.variable}`} suppressHydrationWarning>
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
        className={`font-sans bg-surface text-slate-100 min-h-screen flex flex-col md:flex-row antialiased selection:bg-fo-accent selection:text-on-accent`}
      >
        {/*
          #136: skip-to-content link. Visually hidden until focused (keyboard Tab from page
          load), then jumps straight past the sidebar/sport-switcher chrome to <main>. Every
          page's main content region is given id="main-content" below.
        */}
        <a
          href="#main-content"
          className="sr-only focus:not-sr-only focus:fixed focus:top-2 focus:left-2 focus:z-[100] focus:px-4 focus:py-2 focus:rounded-lg focus:bg-fo-accent focus:text-on-accent focus:text-sm focus:font-semibold focus:shadow-lg"
        >
          Skip to content
        </a>
        <Sidebar generatedAt={generated_at} />
        <div className="flex-1 flex flex-col min-w-0 overflow-x-hidden">
          {/* App header with the shared site search (front-office#318); the index is fetched from the
              site root (PAGES_BASE_PATH), not this app's /nfl basePath. */}
          <SiteSearchHeader sport="nfl" siteBase={process.env.PAGES_BASE_PATH ?? ''} />
          <SwitchArrivalNote current="nfl" />
          <main id="main-content" className="flex-1 pb-10">
            {/* Hub tab bar above each page's h1 (front-office#270); hidden outside multi-tab hubs. */}
            <HubTabBar config={SPORT_CONFIG} className="max-w-7xl mx-auto w-full px-4 sm:px-6 lg:px-8 pt-6 -mb-4" />
            {children}
          </main>
          <footer className="border-t border-slate-800 bg-surface-raised/50 py-8 text-center text-xs text-slate-400 font-sans">
            <div className="max-w-7xl mx-auto px-4 mb-6 flex flex-col sm:flex-row items-center justify-between gap-2">
              <span>NFL Season Projections System • 1,000-Season Monte Carlo</span>
              <span>Ensemble Architecture (EPA-based Ridge Massey + Dynamic Elo)</span>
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
