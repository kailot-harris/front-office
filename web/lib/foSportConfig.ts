/**
 * NBA per-sport values for the shared UI (front-office#274) and its hubs
 * (front-office#270 / #277, spec 2026-12-08 decision 2). This file is NOT synced.
 *
 * Every existing page keeps its URL and is one tab in a hub; a hub link goes to its
 * first tab. `matches` lists sub-pages (methodology pages, team pages) that mark their
 * parent tab active without getting a tab of their own. Hub names and order come
 * from lib/navOrder.ts, which is byte-identical in all four sports.
 *
 * Icons are Front Office icon-set keys (lib/fo-icon-sets): each hub uses the icon of
 * its first page.
 */
import type { Hub, HubConfig } from '@/components/fo-shared/hubConfig';
import { HUB_ORDER, hubLabel, type HubId } from '@/lib/navOrder';

const hub = (id: HubId, icon: string, tabs: Hub['tabs']): Hub => ({ id, label: hubLabel(id), icon, tabs });

export const SPORT_CONFIG: HubConfig = {
  sport: 'nba',
  sportColor: 'var(--fo-accent)',
  homeHref: '/',
  hubs: [
    hub('today', 'matchups', [
      { label: 'Matchups', href: '/matchups' },
      { label: 'Live wall', href: '/live-wall' },
      { label: 'Momentum', href: '/momentum' },
    ]),
    hub('standings-playoffs', 'standings', [
      // NBA has no separate team list: /teams redirects to the standings table
      // (/?tab=table), so it and the team pages (/teams/<TEAM>) mark Standings.
      { label: 'Standings', href: '/', matches: ['/methodology', '/teams'] },
      { label: 'Playoff Simulator', href: '/playoffs' },
      { label: 'Postseason', href: '/postseason' },
    ]),
    hub('players', 'players', [
      { label: 'Ratings', href: '/players' },
      { label: 'Hot Players', href: '/hot-players' },
      { label: 'Change', href: '/change' },
      { label: 'Play Style', href: '/player-dna' },
      { label: 'Clutch', href: '/clutch' },
      { label: 'Defense', href: '/defense' },
      { label: 'Rotations', href: '/rotations' },
      { label: 'Spatial Charts', href: '/shots' },
    ]),
    hub('roster-payroll', 'cap', [
      { label: 'Payroll & Cap', href: '/cap-sheet' },
      { label: 'Coaching', href: '/coaches' },
      { label: 'Offseason', href: '/offseason' },
    ]),
    hub('model', 'diagnostics', [
      { label: 'Diagnostics', href: '/diagnostics' },
      { label: 'Variants', href: '/variants' },
      { label: 'Gallery', href: '/gallery' },
    ]),
  ],
};

// Hubs must follow the shared order.
if (SPORT_CONFIG.hubs.map((h) => h.id).join() !== HUB_ORDER.map((h) => h.id).join()) {
  throw new Error('foSportConfig: hubs are not in HUB_ORDER');
}
