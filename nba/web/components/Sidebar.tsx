'use client';

import React, { useEffect, useRef, useState } from 'react';
import { useDialogFocus } from '@/lib/useDialogFocus';
import Link from 'next/link';
import { FoModuleIcon } from '@/components/FoModuleIcon';
import { usePathname } from 'next/navigation';
import {
  Trophy,
  BarChart3,
  Users,
  Activity,
  Menu,
  X,
  ShieldCheck,
  Layers,
  HelpCircle,
  Calculator,
  Shuffle,
  Crosshair,
  Briefcase,
  Swords,
  Coins,
  Dna,
  Flame,
  CalendarDays,
  TrendingUp,
  Film,
  ArrowLeft,
  ChevronDown,
  Repeat,
  LayoutGrid,
  PanelLeftClose,
  PanelLeftOpen,
} from 'lucide-react';
import { BASE_PATH } from '@/lib/basePath';
import { groupNavItems } from '@/lib/navOrder';
import { SportSwitcher } from '@/components/SportSwitcher';
import { useLiveWallCount, type LiveWallCountGame } from '@/components/live/useLiveWallCount';
import { WALL_PROMOTION_MIN } from '@/lib/live/wallRank';

/**
 * next.config.mjs sets `trailingSlash: true`, so usePathname() returns '/offseason/'
 * while the navItems below are written as '/offseason'. Comparing them directly meant
 * `isActive` was false on every page except the home page, and no nav item was
 * ever highlighted. Strip the trailing slash from both sides before comparing.
 */
const withoutTrailingSlash = (path: string) =>
  path.length > 1 && path.endsWith('/') ? path.slice(0, -1) : path;

const isItemActive = (href: string, pathname: string | null | undefined): boolean => {
  const current = withoutTrailingSlash(pathname ?? '/');
  return current === withoutTrailingSlash(href) || (href === '/' && current === '/teams');
};

/** Desktop sidebar collapsed to its icon rail ('1') or open (anything else). One key
 * shared by all four sports, so switching sport keeps the panel the way it was. */
const SIDEBAR_COLLAPSED_STORAGE_KEY = 'fo-sidebar-collapsed';

function readStoredCollapsed(): boolean {
  if (typeof window === 'undefined') return false;
  try {
    return window.localStorage.getItem(SIDEBAR_COLLAPSED_STORAGE_KEY) === '1';
  } catch {
    return false;
  }
}

function writeStoredCollapsed(collapsed: boolean): void {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.setItem(SIDEBAR_COLLAPSED_STORAGE_KEY, collapsed ? '1' : '0');
  } catch {
    // Ignore storage errors (private browsing / disabled storage).
  }
}

const SIDEBAR_GROUPS_STORAGE_KEY = 'fo-nba-sidebar-groups';

export interface SidebarProps {
  generatedAt?: string;
  /**
   * Live Brier score from projections_diagnostics.json, supplied by the server
   * layout via getDiagnostics(). The Diagnostics badge derives its text from
   * this value — never hardcode the number here, it moves on every pipeline
   * refresh (see tests/drift/content-drift.test.ts).
   */
  brierScore?: number;
  /**
   * season_state from landing_digest.json, read by the server layout. When it
   * is 'offseason', offseason pages lead the sidebar (see lib/navOrder.ts).
   */
  seasonState?: string;
  /**
   * Tracked games near the build date, from the server layout, for the Live wall count
   * badge (#395). The nav entry itself is permanent; the badge only appears once at least
   * WALL_PROMOTION_MIN games are in progress. Omitted (or empty) means no live polling.
   */
  liveWallGames?: readonly LiveWallCountGame[];
}

export const Sidebar: React.FC<SidebarProps> = ({
  generatedAt,
  brierScore,
  seasonState,
  liveWallGames,
}) => {
  const pathname = usePathname();
  const liveWallCount = useLiveWallCount(liveWallGames);
  const [isOpen, setIsOpen] = useState(false);
  const drawerRef = useRef<HTMLDivElement>(null);
  useDialogFocus(drawerRef, isOpen, () => setIsOpen(false));
  const [showSigmaExplainer, setShowSigmaExplainer] = useState(false);
  const [openGroups, setOpenGroups] = useState<Record<string, boolean>>({});

  const [collapsed, setCollapsed] = useState(false);
  useEffect(() => {
    setCollapsed(readStoredCollapsed());
  }, []);
  const setDesktopCollapsed = (next: boolean) => {
    setCollapsed(next);
    writeStoredCollapsed(next);
  };

  useEffect(() => {
    try {
      if (typeof window === 'undefined' || typeof window.localStorage === 'undefined') return;
      const raw = window.localStorage.getItem(SIDEBAR_GROUPS_STORAGE_KEY);
      if (!raw) return;
      const parsed = JSON.parse(raw) as unknown;
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        const sanitized: Record<string, boolean> = {};
        for (const [k, v] of Object.entries(parsed)) {
          if (typeof v === 'boolean') sanitized[k] = v;
        }
        setOpenGroups(sanitized);
      }
    } catch {
      // Ignore unavailable or malformed localStorage
    }
  }, []);

  // Front Office icon-set key for each page (the same keys as the landing page's
  // module icons). The lucide icon shows when the visitor's icon setting is off.
  const FO_IC: Record<string, string> = {
    '/': 'standings', '/teams': 'teams', '/offseason': 'offseason', '/cap-sheet': 'cap', '/variants': 'variants',
    '/players': 'players', '/player-dna': 'dna', '/defense': 'defense', '/clutch': 'clutch',
    '/rotations': 'rotations', '/shots': 'shots', '/coaches': 'coaches', '/matchups': 'matchups',
    '/live-wall': 'livewall', '/momentum': 'momentum', '/playoffs': 'sim', '/diagnostics': 'diagnostics', '/gallery': 'gallery',
  };

  // Flat NAV_ITEMS array kept intact for tools/check_sport_nav_sync.mjs.
  const NAV_ITEMS = [
    {
      href: '/',
      label: 'Season Standings',
      badge: '30 Teams',
      icon: Trophy,
      desc: 'Win distributions & franchise table',
    },
    {
      href: '/teams',
      label: 'Standings Table',
      icon: Layers,
      desc: 'Sortable table of all 30 teams',
    },
    {
      href: '/offseason',
      label: 'Offseason Moves',
      badge: 'Trades • FA • Draft',
      icon: Shuffle,
      desc: 'Impact analysis & trade machine',
    },
    {
      href: '/cap-sheet',
      label: 'Payroll & Cap',
      badge: 'CBA 2026-2027',
      icon: Coins,
      desc: 'Apron handcuffs & tax brackets',
    },
    {
      href: '/variants',
      label: 'Model Variants',
      badge: '4 Engines',
      icon: BarChart3,
      desc: 'Divergence matrix & weights',
    },
    {
      href: '/players',
      label: 'Player Ratings & Projections',
      badge: '330 Pool',
      icon: Users,
      desc: 'Outliers & rate distributions',
    },
    {
      href: '/player-dna',
      label: 'Player DNA & Peer Comps',
      badge: '15-D Manifold',
      icon: Dna,
      desc: 'Archetypes & current-season comps',
    },
    {
      href: '/defense',
      label: 'Defense',
      badge: 'Switch Matrix',
      icon: ShieldCheck,
      desc: 'Positional entropy & rim deterrence',
    },
    {
      href: '/clutch',
      label: 'True Clutch Index',
      badge: 'Leverage LI',
      icon: Flame,
      desc: 'USCI, TS% resilience & c-dWPA',
    },
    {
      href: '/rotations',
      label: 'Rotations',
      icon: Repeat,
      desc: 'Lineups & pairings that work',
    },
    {
      href: '/shots',
      label: 'Spatial Charts',
      badge: 'Hot Zones',
      icon: Crosshair,
      desc: 'Empirical Bayes & binomial z',
    },
    {
      href: '/coaches',
      label: 'Coaching Staffs',
      badge: '30 Staffs',
      icon: Briefcase,
      desc: 'Tactics, ATO & CVA lift',
    },
    {
      href: '/matchups',
      label: 'Matchups',
      badge: 'Weekly Grid',
      icon: CalendarDays,
      desc: 'Per-game projections, scores & grades',
    },
    {
      href: '/live-wall',
      label: 'Live wall',
      // Promotion only (#395): the entry is permanent, the badge appears on a heavy slate.
      badge: liveWallCount >= WALL_PROMOTION_MIN ? `${liveWallCount} Live` : undefined,
      icon: LayoutGrid,
      desc: 'Every game in progress, ranked',
    },
    {
      href: '/momentum',
      label: 'Momentum Board',
      badge: '5 / 10 / 18 Games',
      icon: TrendingUp,
      desc: 'Who is trending up or down',
    },
    {
      href: '/playoffs',
      label: 'Playoff Simulator',
      badge: '10k Sims',
      icon: Swords,
      desc: '7-game Monte Carlo series',
    },
    {
      href: '/diagnostics',
      label: 'Diagnostics',
      badge:
        typeof brierScore === 'number'
          ? `Brier ${brierScore.toFixed(4)}`
          : 'Brier n/a',
      icon: Activity,
      desc: 'Reliability & calibration curve',
    },
    {
      href: '/gallery',
      label: 'Visual Gallery',
      badge: '5 Animations',
      icon: Film,
      desc: 'Animated races & simulation GIFs',
    },
  ];

  const navGroups = groupNavItems(NAV_ITEMS, seasonState);
  const activeGroupId = navGroups.find((group) =>
    group.items.some((item) => isItemActive(item.href, pathname)),
  )?.id;

  const toggleGroup = (groupId: string, currentlyOpen: boolean) => {
    if (groupId === activeGroupId) return;
    const next = { ...openGroups, [groupId]: !currentlyOpen };
    setOpenGroups(next);
    try {
      if (typeof window !== 'undefined' && typeof window.localStorage !== 'undefined') {
        window.localStorage.setItem(SIDEBAR_GROUPS_STORAGE_KEY, JSON.stringify(next));
      }
    } catch {
      // Ignore unavailable localStorage
    }
  };

  const renderNavContent = (idPrefix: 'desktop' | 'mobile') => (
    <div className="flex flex-col h-full justify-between p-4">
      <div className="space-y-6 flex-1 overflow-y-auto min-h-0">
        {/* Front Office home (#220). A plain anchor, not next/link, so the sport
            basePath is not prepended; kept out of navItems for the nav sync check. */}
        <div className="pb-3 border-b border-slate-800/80 flex items-center justify-between gap-2">
          <a
            href="/front-office/"
            className="flex items-center gap-2 px-2 py-1 rounded-lg text-sm font-semibold text-accent-400 hover:text-accent-500 hover:underline transition-colors"
          >
            <ArrowLeft className="w-4 h-4 flex-shrink-0" aria-hidden="true" />
            <span>Front Office home</span>
          </a>
          {idPrefix === 'desktop' && (
            <button
              type="button"
              onClick={() => setDesktopCollapsed(true)}
              aria-label="Collapse sidebar"
              title="Collapse sidebar"
              data-testid="sidebar-collapse"
              className="p-1.5 rounded-lg text-slate-400 hover:text-white hover:bg-slate-800 transition-colors flex-shrink-0"
            >
              <PanelLeftClose className="w-4 h-4" aria-hidden="true" />
            </button>
          )}
        </div>

        {/* Sport switcher (#212), shared component; desktop sidebar and phone drawer. */}
        <SportSwitcher current="nba" />

        {/* Brand Header with Halloween Basketball Button Logo */}
        <div className="flex items-center gap-3 px-2 pt-1 pb-2 border-b border-slate-800/80">
          <div className="w-11 h-11 rounded-xl overflow-hidden border border-orange-500/30 shadow-lg shadow-orange-500/20 flex-shrink-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={`${BASE_PATH}/sport-icons/nba.png`} alt="" width={44} height={44} className="w-full h-full object-cover" />
          </div>
          <div className="min-w-0">
            <div className="flex items-center gap-1.5">
              <span className="w-1.5 h-1.5 rounded-full bg-orange-400 shadow-[0_0_8px_#fb923c]" />
              <span className="font-space font-bold text-base text-white tracking-wide">
                <span className="text-orange-400">NBA</span> ANALYTICS
              </span>
            </div>
            <div className="w-full h-[2px] bg-gradient-to-r from-orange-400 via-orange-500/40 to-transparent rounded-full mt-1 mb-1" />
            <p className="text-[11px] sm:text-[10px] text-slate-400 font-mono tracking-tight">Season Projections 2026-2027</p>
          </div>
        </div>

        {/* Navigation Links */}
        <nav aria-label="Main navigation" className="space-y-3">
          {navGroups.map((group) => {
            const isGroupOpen =
              group.id === activeGroupId || (openGroups[group.id] ?? group.defaultOpen);
            return (
              <div key={group.id} className="space-y-1">
                <button
                  type="button"
                  aria-expanded={isGroupOpen}
                  onClick={() => toggleGroup(group.id, isGroupOpen)}
                  className="w-full flex items-center justify-between px-2 py-1.5 rounded-lg text-[11px] sm:text-[10px] font-bold uppercase tracking-wider text-slate-400 hover:text-slate-200 hover:bg-slate-800/40 transition-colors font-mono"
                >
                  <span>{group.label}</span>
                  <ChevronDown
                    className={`w-3.5 h-3.5 transition-transform duration-150 ${
                      isGroupOpen ? 'rotate-0' : '-rotate-90'
                    }`}
                    aria-hidden="true"
                  />
                </button>
                {isGroupOpen && (
                  <div className="space-y-1">
                    {group.items.map((item) => {
                      const Icon = item.icon;
                      const isActive = isItemActive(item.href, pathname);
                      return (
                        <Link
                          key={item.href}
                          href={item.href}
                          aria-current={isActive ? 'page' : undefined}
                          onClick={() => setIsOpen(false)}
                          className={`group flex items-start gap-3 px-3 py-2.5 rounded-xl text-sm font-medium transition-all ${
                            isActive
                              ? 'bg-accent-600 text-white shadow-lg shadow-accent-600/30'
                              : 'text-slate-300 hover:text-white hover:bg-slate-800/60'
                          }`}
                        >
                          <Icon
                            className={`fo-lucide w-5 h-5 mt-0.5 flex-shrink-0 ${
                              isActive ? 'text-white' : 'text-slate-400 group-hover:text-emerald-400'
                            }`}
                          />
                          {FO_IC[item.href] && (
                            <FoModuleIcon
                              ic={FO_IC[item.href]}
                              className={`fo-nav-ic w-5 h-5 mt-0.5 flex-shrink-0 ${
                                isActive ? 'text-white' : 'text-slate-400 group-hover:text-emerald-400'
                              }`}
                            />
                          )}
                          <div className="min-w-0 flex-1">
                            <div className="flex items-center justify-between">
                              <span className="font-semibold">{item.label}</span>
                              {item.badge && (
                                <span
                                  className={`text-[11px] sm:text-[10px] px-1.5 py-0.2 rounded font-mono font-medium ${
                                    isActive ? 'bg-black/25 text-white' : 'bg-slate-800 text-slate-400'
                                  }`}
                                >
                                  {item.badge}
                                </span>
                              )}
                            </div>
                            <p
                              className={`text-[11px] truncate ${
                                isActive ? 'text-accent-100' : 'text-slate-500'
                              }`}
                            >
                              {item.desc}
                            </p>
                          </div>
                        </Link>
                      );
                    })}
                  </div>
                )}
              </div>
            );
          })}
        </nav>

        {/* Engine Metadata Card */}
        <div className="bg-surface/70 border border-slate-800/80 rounded-xl p-3.5 space-y-2.5">
          <div className="flex items-center gap-1.5 text-xs font-bold text-amber-400 uppercase tracking-wide">
            <Layers className="w-3.5 h-3.5" />
            <span>Simulation Spec</span>
          </div>
          <div className="grid grid-cols-2 gap-2 text-xs">
            <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50">
              <span className="text-[11px] sm:text-[10px] text-slate-400 block">Monte Carlo</span>
              <span className="font-mono font-bold text-slate-200">1,000 Sims</span>
            </div>
            <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50">
              <span className="text-[11px] sm:text-[10px] text-slate-400 block">Total Games</span>
              <span className="font-mono font-bold text-slate-200">1.23M</span>
            </div>
            
            {/* Margin Sigma with ? Explainer Bubble & Compact Popover */}
            <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50 relative">
              <div className="flex items-center justify-between">
                <span className="text-[11px] sm:text-[10px] text-slate-400 block">Margin σ</span>
                <button
                  type="button"
                  onClick={() => setShowSigmaExplainer(!showSigmaExplainer)}
                  className="min-w-6 min-h-6 flex items-center justify-center text-amber-400 hover:text-amber-300 p-0.5 rounded hover:bg-slate-800 transition-colors"
                  aria-label="What does margin sigma mean?"
                  title="What does margin sigma mean? Click for explainer."
                >
                  <HelpCircle className="w-3 h-3" />
                </button>
              </div>
              <span className="font-mono font-bold text-slate-200">11.8 pts</span>

              {/* Localized Compact Popover Card (Not Full Page) */}
              {showSigmaExplainer && (
                <>
                  <div
                    className="fixed inset-0 z-40 bg-transparent"
                    onClick={() => setShowSigmaExplainer(false)}
                  />
                  <div className="absolute left-0 md:left-full md:ml-3 bottom-full mb-2 md:bottom-auto md:-top-16 z-50 w-72 sm:w-80 bg-surface-raised border border-slate-700 rounded-xl p-3.5 shadow-2xl space-y-2.5 animate-in fade-in zoom-in-95 duration-150 text-slate-200">
                    <div className="flex items-center justify-between border-b border-slate-800 pb-2">
                      <div className="flex items-center gap-1.5 text-xs font-bold text-amber-400">
                        <Calculator className="w-3.5 h-3.5" />
                        <span>Margin σ = 11.8 pts</span>
                      </div>
                      <button
                        onClick={() => setShowSigmaExplainer(false)}
                        className="min-w-6 min-h-6 flex items-center justify-center p-1 rounded text-slate-400 hover:text-white hover:bg-slate-800"
                      >
                        <X className="w-3 h-3" />
                      </button>
                    </div>

                    <p className="text-[11px] text-slate-300 leading-relaxed">
                      Standard deviation of single-game score differentials around expected margin. Converts point margins into game win probabilities:
                    </p>

                    <div className="bg-surface p-2 rounded border border-slate-800 font-mono text-[10.5px] text-emerald-400 font-semibold">
                      P(Win) = Φ( Expected_Margin / 11.8 )
                    </div>

                    <div className="space-y-1 font-mono text-[10.5px]">
                      <div className="flex justify-between text-slate-300">
                        <span>Even matchup (0.0 pt):</span>
                        <span className="font-bold text-white">50.0%</span>
                      </div>
                      <div className="flex justify-between text-slate-300">
                        <span>+3.5 pt favorite:</span>
                        <span className="font-bold text-white">61.7%</span>
                      </div>
                      <div className="flex justify-between text-slate-300">
                        <span>+6.0 pt favorite:</span>
                        <span className="font-bold text-white">69.5%</span>
                      </div>
                      <div className="flex justify-between text-slate-300">
                        <span>+12.0 pt favorite:</span>
                        <span className="font-bold text-white">84.6%</span>
                      </div>
                    </div>
                  </div>
                </>
              )}
            </div>

            <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50">
              <span className="text-[11px] sm:text-[10px] text-slate-400 block">Variants</span>
              <span className="font-mono font-bold text-indigo-400">4 Blend</span>
            </div>
          </div>
        </div>
      </div>

      {/* Footer */}
      <div className="pt-4 border-t border-slate-800/80 space-y-2">
        {generatedAt && (
          <div className="flex items-center justify-between text-[11px] sm:text-[10px] text-slate-500 font-mono px-1">
            <span>Updated</span>
            <time dateTime={generatedAt}>{generatedAt.slice(0, 16).replace('T', ' ')} UTC</time>
          </div>
        )}
      </div>
    </div>
  );

  return (
    <>
      {/* Mobile Header Bar (shown only on small screens) */}
      <div className="relative md:hidden sticky top-0 z-40 bg-surface-raised/95 backdrop-blur-md border-b border-slate-800 px-4 py-3 flex items-center justify-between">
        <div className="flex items-center gap-2.5">
          <div className="w-9 h-9 rounded-lg overflow-hidden border border-orange-500/30 shadow-md flex-shrink-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={`${BASE_PATH}/sport-icons/nba.png`} alt="" width={36} height={36} className="w-full h-full object-cover" />
          </div>
          <div>
            <div className="flex items-center gap-1.5">
              <span className="w-1.5 h-1.5 rounded-full bg-orange-400 shadow-[0_0_8px_#fb923c]" />
              <span className="font-space font-bold text-sm tracking-wide text-white">
                <span className="text-orange-400">NBA</span> ANALYTICS
              </span>
              <span className="text-[11px] sm:text-[10px] text-slate-400 font-mono ml-1.5">2026-2027</span>
            </div>
          </div>
        </div>
        <button
          onClick={() => setIsOpen(!isOpen)}
          aria-label="Toggle navigation menu"
          className="p-2 rounded-lg bg-slate-800 text-slate-300 hover:text-white hover:bg-slate-700 transition-colors"
        >
          {isOpen ? <X className="w-5 h-5" /> : <Menu className="w-5 h-5" />}
        </button>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-orange-400 via-orange-500/40 to-transparent" />
      </div>

      {/* Mobile Drawer Overlay */}
      {isOpen && (
        <div className="md:hidden fixed inset-0 z-50 flex">
          <div
            className="fixed inset-0 bg-surface/80 backdrop-blur-sm transition-opacity"
            onClick={() => setIsOpen(false)}
          />
          <div
            ref={drawerRef}
            role="dialog"
            aria-modal="true"
            aria-label="Site navigation"
            className="relative w-72 max-w-[85vw] bg-surface-raised border-r border-slate-800 h-full z-10 flex flex-col shadow-2xl">
            <div className="absolute top-3 right-3">
              <button
                onClick={() => setIsOpen(false)}
                className="p-1.5 rounded-lg bg-slate-800 text-slate-400 hover:text-white"
              >
                <X className="w-4 h-4" />
              </button>
            </div>
            {renderNavContent('mobile')}
          </div>
        </div>
      )}

      {/* Desktop sidebar: full panel, or an icon rail once the user collapses it (kept per browser). */}
      {collapsed ? (
        <aside
          data-testid="sidebar-rail"
          className="hidden md:flex w-16 flex-col items-center gap-3 flex-shrink-0 h-screen sticky top-0 py-4 bg-surface-raised/90 backdrop-blur-md border-r border-slate-800 z-30"
        >
          <button
            type="button"
            onClick={() => setDesktopCollapsed(false)}
            aria-label="Expand sidebar"
            title="Expand sidebar"
            data-testid="sidebar-expand"
            className="p-2 rounded-lg text-slate-400 hover:text-white hover:bg-slate-800 transition-colors"
          >
            <PanelLeftOpen className="w-5 h-5" aria-hidden="true" />
          </button>
          <a href="/front-office/" aria-label="Front Office home" title="Front Office home" className="block w-9 h-9 rounded-lg overflow-hidden border border-orange-500/30 flex-shrink-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={`${BASE_PATH}/sport-icons/nba.png`} alt="" width={36} height={36} className="w-full h-full object-cover" />
          </a>
          <nav aria-label="Main navigation" className="flex-1 min-h-0 overflow-y-auto flex flex-col items-center gap-1 border-t border-slate-800/80 pt-3">
            {navGroups.flatMap((group) => group.items).map((item) => {
              const Icon = item.icon;
              const isActive = isItemActive(item.href, pathname);
              const tone = isActive ? 'text-white' : 'text-slate-400 group-hover:text-emerald-400';
              return (
                <Link
                  key={item.href}
                  href={item.href}
                  aria-label={item.label}
                  title={item.label}
                  aria-current={isActive ? 'page' : undefined}
                  className={`group p-2.5 rounded-xl transition-all ${
                    isActive ? 'bg-accent-600 shadow-lg shadow-accent-600/30' : 'hover:bg-slate-800/60'
                  }`}
                >
                  <Icon className={`fo-lucide w-5 h-5 ${tone}`} aria-hidden="true" />
                  {FO_IC[item.href] && <FoModuleIcon ic={FO_IC[item.href]} className={`fo-nav-ic w-5 h-5 ${tone}`} />}
                </Link>
              );
            })}
          </nav>
        </aside>
      ) : (
        <aside className="hidden md:flex w-72 flex-col flex-shrink-0 h-screen sticky top-0 bg-surface-raised/90 backdrop-blur-md border-r border-slate-800 z-30">
          {renderNavContent('desktop')}
        </aside>
      )}
    </>
  );
};
