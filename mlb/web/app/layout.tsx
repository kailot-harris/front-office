import type { Metadata, Viewport } from 'next';
import Script from 'next/script';
import { GeistSans, GeistMono } from 'geist/font';
// globals.css pulls in the shared tokens and the Front Office themes first; fo-site.css
// (switcher, icon sets, motion) comes last, as on the landing page.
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
// the origin; BASE_PATH supplies /front-office/mlb, because Next's basePath does
// not rewrite hand-written paths like the image below. No canonical or og:url is
// set here: this layout wraps every route, and both would point them all at home.
const SOCIAL_TITLE = 'MLB Analytics: Sabermetric Projections & Postseason Simulator';
const SOCIAL_DESCRIPTION =
  '162-game projections for all 30 MLB clubs, 1,279 player forecasts, luxury tax sheets, spatial analytics and a 10,000-run postseason simulator.';
const SOCIAL_IMAGE = `${BASE_PATH}/social/og-card.png`;

export const metadata: Metadata = {
  metadataBase: new URL('https://kailot-harris.github.io'),
  title: {
    template: '%s | MLB Front Office',
    default: 'MLB Sabermetric Projections | 162-Game & 10,000-Sim Postseason Engine',
  },
  description:
    'Explore MLB projections for 30 teams, 630 batters, and 649 pitchers using pitcher Elo, empirical Bayes, Pythagenpat, and a 10,000-run postseason simulator.',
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

export const viewport: Viewport = {
  // Matches --fo-surface for data-site="mlb" in each colour scheme.
  themeColor: [
    { media: '(prefers-color-scheme: light)', color: 'oklch(0.97 0.0039 48)' },
    { media: '(prefers-color-scheme: dark)', color: 'oklch(0.16 0.0056 48)' },
  ],
  colorScheme: 'light dark',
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
    <html lang="en" data-site="mlb" className={`${GeistSans.variable} ${GeistMono.variable}`} suppressHydrationWarning>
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
        className={`font-sans bg-surface text-slate-100 min-h-screen flex flex-col md:flex-row antialiased selection:bg-accent-600 selection:text-fo-on-accent`}
      >
        <a
          href="#main-content"
          className="sr-only focus:not-sr-only focus:absolute focus:left-3 focus:top-3 focus:z-[100] focus:rounded-lg focus:bg-accent-600 focus:px-4 focus:py-2 focus:text-sm focus:font-bold focus:text-fo-on-accent focus:shadow-xl"
        >
          Skip to content
        </a>
        <Sidebar generatedAt={generated_at} />
        <div className="flex-1 flex flex-col min-w-0 overflow-x-hidden">
          {/* App header with the shared site search (front-office#318); the index is fetched from the
              site root (PAGES_BASE_PATH), not this app's /mlb basePath. */}
          <SiteSearchHeader sport="mlb" siteBase={process.env.PAGES_BASE_PATH ?? ''} />
          <SwitchArrivalNote current="mlb" />
          <main id="main-content" className="flex-1 pb-10">
            {/* Hub tab bar above each page's h1 (front-office#270); hidden outside multi-tab hubs. */}
            <HubTabBar config={SPORT_CONFIG} className="max-w-7xl mx-auto w-full px-4 sm:px-6 lg:px-8 pt-6 -mb-4" />
            {children}
          </main>
          <footer className="border-t border-slate-800 bg-surface-raised/50 py-8 text-center text-xs text-slate-400 font-sans">
            <div className="max-w-7xl mx-auto px-4 mb-6 flex flex-col sm:flex-row items-center justify-between gap-2">
              <span>MLB Quantitative Sabermetric Engine • 162-Game & 10,000-Sim Postseason Monte Carlo</span>
              <span>4 Model Variants (Pitcher Elo, Empirical Bayes, Pythagenpat, Marcel/Bullpen) + Ensemble</span>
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
