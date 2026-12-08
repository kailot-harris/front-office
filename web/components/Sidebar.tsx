'use client';

import React, { useState, useRef, useCallback, useEffect } from 'react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { BASE_PATH } from '@/lib/basePath';
import { useFocusTrap } from '@/lib/useFocusTrap';
import {
  Trophy,
  BarChart3,
  Users,
  Activity,
  Menu,
  X,
  Swords,
  Crosshair,
  Briefcase,
  Shield,
  Dna,
  Flame,
  CalendarDays,
  Layers,
  HelpCircle,
  Calculator,
  Sparkles,
  Film,
  ArrowLeft,
  ChevronDown,
  PanelLeftClose,
  PanelLeftOpen,
} from 'lucide-react';
import { groupNavItems } from '@/lib/navOrder';
import { SportSwitcher } from '@/components/SportSwitcher';
import { FoModuleIcon } from '@/components/FoModuleIcon';

/**
 * next.config.mjs sets `trailingSlash: true`, so usePathname() returns '/matchups/'
 * while the navItems below are written as '/matchups'. Comparing them directly meant
 * `isActive` was false on every page except the home page, and no nav item was
 * ever highlighted. Strip the trailing slash from both sides before comparing.
 */
// Front Office icon-set key for each page (the same keys as the landing page's
// module icons). The lucide icon shows when the visitor's icon setting is off.
const FO_IC: Record<string, string> = {
  '/': 'standings', '/teams': 'teams', '/offseason': 'offseason', '/retrospective': 'retrospective', '/matchups': 'matchups',
  '/variants': 'variants', '/players': 'players', '/player-dna': 'dna', '/clutch': 'clutch', '/shots': 'shots',
  '/defense': 'defense', '/cap-sheet': 'cap', '/coaches': 'coaches', '/bracket-2026': 'bracket', '/playoffs': 'sim',
  '/diagnostics': 'diagnostics', '/gallery': 'gallery',
};

const withoutTrailingSlash = (path: string) =>
  path.length > 1 && path.endsWith('/') ? path.slice(0, -1) : path;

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

const SIDEBAR_GROUPS_STORAGE_KEY = 'wnba:sidebar:open-groups';

function readStoredGroups(): Record<string, boolean> {
  if (typeof window === 'undefined') return {};
  try {
    const raw = window.localStorage.getItem(SIDEBAR_GROUPS_STORAGE_KEY);
    if (!raw) return {};
    const parsed: unknown = JSON.parse(raw);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return {};
    const result: Record<string, boolean> = {};
    for (const [k, v] of Object.entries(parsed)) {
      if (typeof v === 'boolean') {
        result[k] = v;
      }
    }
    return result;
  } catch {
    return {};
  }
}

function writeStoredGroups(groups: Record<string, boolean>): void {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.setItem(SIDEBAR_GROUPS_STORAGE_KEY, JSON.stringify(groups));
  } catch {
    // localStorage unavailable (private mode, sandboxed iframe) — keep in-memory state.
  }
}

export interface SidebarProps {
  generatedAt?: string;
  /** `season_state` from landing_digest.json, read at build time by the layout (#221). */
  seasonState?: string;
}

export const Sidebar: React.FC<SidebarProps> = ({ generatedAt, seasonState }) => {
  const pathname = usePathname();
  const [isOpen, setIsOpen] = useState(false);
  const drawerRef = useRef<HTMLDivElement | null>(null);
  const closeDrawer = useCallback(() => setIsOpen(false), []);
  useFocusTrap(drawerRef, isOpen, closeDrawer);
  const [showSigmaExplainer, setShowSigmaExplainer] = useState(false);

  const [collapsed, setCollapsed] = useState(false);
  useEffect(() => {
    setCollapsed(readStoredCollapsed());
  }, []);
  const setDesktopCollapsed = (next: boolean) => {
    setCollapsed(next);
    writeStoredCollapsed(next);
  };

  // Every nav item; the display order comes from orderNavItems (#221), never
  // from the position in this array.
  const navItems = [
    {
      href: '/offseason',
      label: 'Offseason Moves',
      badge: 'Weekly Pulse',
      icon: Sparkles,
      desc: 'State-diff transactions & 2027 CBA intelligence',
    },
    {
      href: '/retrospective',
      label: 'Retrospective',
      badge: 'Recap',
      icon: Sparkles,
      desc: '2026 Season recap & model variants',
    },
    {
      href: '/',
      label: 'Season Standings',
      badge: '15 Teams',
      icon: Trophy,
      desc: 'Win distributions & franchise table',
    },
    {
      href: '/teams',
      label: 'Standings Table',
      badge: 'Table',
      icon: Layers,
      desc: 'Sortable table of all 15 franchises',
    },
    {
      href: '/matchups',
      label: 'Matchups',
      badge: 'By Week',
      icon: CalendarDays,
      desc: 'Week slate, scores & graded forecasts',
    },
    {
      href: '/variants',
      label: 'Model Variants',
      badge: 'RAPM',
      icon: BarChart3,
      desc: 'Divergence matrix & weights',
    },
    {
      href: '/players',
      label: 'Player Ratings & Projections',
      badge: 'Props',
      icon: Users,
      desc: 'Rate distributions & outliers',
    },
    {
      href: '/player-dna',
      label: 'Player DNA & Peer Comps',
      badge: '16-D',
      icon: Dna,
      desc: 'Fingerprints & historical comps',
    },
    {
      href: '/clutch',
      label: 'True Clutch Index',
      badge: 'Leverage',
      icon: Flame,
      desc: 'Shot creation & pressure fragility',
    },
    {
      href: '/shots',
      label: 'Spatial Charts',
      badge: '14 Zones',
      icon: Crosshair,
      desc: 'Half-court spatial heatmaps',
    },
    {
      href: '/defense',
      label: 'Defense',
      badge: 'Versatility',
      icon: Shield,
      desc: 'Entropy & rim suppression',
    },
    {
      href: '/cap-sheet',
      label: 'Payroll & Cap',
      badge: 'CBA',
      icon: Calculator,
      desc: 'Hard cap, salary limits & roster facts',
    },
    {
      href: '/coaches',
      label: 'Coaching Staffs',
      badge: 'ATO',
      icon: Briefcase,
      desc: 'Tactical impact & system lift',
    },
    {
      href: '/bracket-2026',
      label: '2026 Bracket',
      badge: 'Postseason',
      icon: Trophy,
      desc: 'Prediction beside result, per round',
    },
    {
      href: '/playoffs',
      label: 'Playoff Simulator',
      badge: 'Bracket',
      icon: Swords,
      desc: 'Series Monte Carlo simulation',
    },
    {
      href: '/diagnostics',
      label: 'Diagnostics',
      badge: 'Calibration',
      icon: Activity,
      desc: 'Reliability & calibration curve',
    },
    {
      href: '/gallery',
      label: 'Visual Gallery',
      badge: '12 Charts',
      icon: Film,
      desc: 'Animated races & pipeline visuals',
    },
  ];

  const groupedNavItems = groupNavItems(navItems, seasonState);

  const isPathActive = (href: string) => {
    const current = withoutTrailingSlash(pathname ?? '/');
    return current === withoutTrailingSlash(href) || (href === '/' && current === '/teams');
  };

  const activeGroupId = groupedNavItems.find((group) =>
    group.items.some((item) => isPathActive(item.href)),
  )?.id;

  const [manualGroups, setManualGroups] = useState<Record<string, boolean>>({});

  useEffect(() => {
    setManualGroups(readStoredGroups());
  }, []);

  const toggleGroup = (groupId: string, defaultOpen: boolean) => {
    if (groupId === activeGroupId) {
      return;
    }
    setManualGroups((prev) => {
      const currentOpen = prev[groupId] ?? defaultOpen;
      const next = { ...prev, [groupId]: !currentOpen };
      writeStoredGroups(next);
      return next;
    });
  };

  const renderNavLink = (item: {
    href: string;
    label: string;
    badge: string;
    icon: React.ComponentType<{ className?: string }>;
    desc: string;
  }) => {
    const Icon = item.icon;
    const isActive = isPathActive(item.href);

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
            isActive ? 'text-white' : 'text-slate-400 group-hover:text-accent-400'
          }`}
        />
        {FO_IC[item.href] && (
          <FoModuleIcon
            ic={FO_IC[item.href]}
            className={`fo-nav-ic w-5 h-5 mt-0.5 flex-shrink-0 ${
              isActive ? 'text-white' : 'text-slate-400 group-hover:text-accent-400'
            }`}
          />
        )}
        <div className="min-w-0 flex-1">
          <div className="flex items-center justify-between">
            <span className="font-semibold">{item.label}</span>
            <span
              className={`text-[11px] sm:text-[10px] px-1.5 py-0.2 rounded font-mono font-medium ${
                isActive ? 'border border-on-accent/50 text-on-accent' : 'bg-slate-800 text-slate-400'
              }`}
            >
              {item.badge}
            </span>
          </div>
          <p
            className={`text-[11px] truncate ${
              isActive ? 'text-accent-100' : 'text-slate-400'
            }`}
          >
            {item.desc}
          </p>
        </div>
      </Link>
    );
  };

  const renderNavContent = (idPrefix: string) => (
    <div className="flex flex-col h-full justify-between p-4">
      <div className="space-y-6 flex-1 overflow-y-auto min-h-0">
        {/* #220: back to the Front Office landing. A plain anchor (not Next Link,
            not BASE_PATH) so the sport base path is not prepended; kept outside
            navItems so the aggregator's nav sync check ignores it. */}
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
        <SportSwitcher current="wnba" />
        <div className="flex items-center gap-3 px-2 pt-1 pb-2 border-b border-slate-800/80">
          <div className="w-11 h-11 rounded-xl overflow-hidden border border-indigo-500/30 shadow-lg shadow-indigo-500/20 flex-shrink-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={`${BASE_PATH}/sport-icons/wnba.png`} alt="" width={44} height={44} className="w-full h-full object-cover" />
          </div>
          <div className="min-w-0">
            <div className="flex items-center gap-1.5">
              <span className="w-1.5 h-1.5 rounded-full bg-violet-400 shadow-[0_0_8px_#a78bfa]" />
              <span className="font-space font-bold text-base text-white tracking-wide">
                <span className="text-violet-400">WNBA</span> ANALYTICS
              </span>
            </div>
            <div className="w-full h-[2px] bg-gradient-to-r from-violet-400 via-violet-500/40 to-transparent rounded-full mt-1 mb-1" />
            <p className="text-[11px] sm:text-[10px] text-slate-400 font-mono tracking-tight">2026-2027 Off-Season</p>
          </div>
        </div>

        {/* 5 collapsible sections (#230); active group is always open. */}
        <nav aria-label="Primary navigation" className="space-y-3">
          {groupedNavItems.map((group) => {
            const isExpanded =
              group.id === activeGroupId || (manualGroups[group.id] ?? group.defaultOpen);
            return (
              <div key={group.id} className="space-y-1">
                <button
                  type="button"
                  aria-expanded={isExpanded}
                  aria-controls={`${idPrefix}-nav-group-${group.id}`}
                  onClick={() => toggleGroup(group.id, group.defaultOpen)}
                  className="w-full flex items-center justify-between px-2 py-1.5 text-[11px] font-semibold uppercase tracking-wider text-slate-400 hover:text-slate-200 rounded-lg hover:bg-slate-800/40 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent-500"
                >
                  <span>{group.label}</span>
                  <ChevronDown
                    className={`w-3.5 h-3.5 transition-transform duration-150 ${
                      isExpanded ? 'rotate-0' : '-rotate-90'
                    }`}
                    aria-hidden="true"
                  />
                </button>
                {isExpanded && (
                  <div id={`${idPrefix}-nav-group-${group.id}`} className="space-y-1">
                    {group.items.map(renderNavLink)}
                  </div>
                )}
              </div>
            );
          })}
        </nav>

        {/* Simulation Spec Footer Box */}
        <div className="space-y-2 pt-2 border-t border-slate-800/80">
          <div className="bg-surface/50 rounded-xl p-3 border border-slate-800/80 space-y-2">
            <div className="flex items-center gap-1.5 text-xs font-semibold text-slate-300">
              <Layers className="w-3.5 h-3.5" />
              <span>Simulation Spec</span>
            </div>
            <div className="grid grid-cols-2 gap-2 text-xs">
              <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50">
                <span className="text-[11px] sm:text-[10px] text-slate-400 block">Schedule</span>
                <span className="font-mono font-bold text-slate-200">330 Games</span>
              </div>
              <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50">
                <span className="text-[11px] sm:text-[10px] text-slate-400 block">Simulations</span>
                <span className="font-mono font-bold text-slate-200">1,000 Sims</span>
              </div>

              {/* Margin Sigma with ? Explainer Bubble & Compact Popover */}
              <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50 relative">
                <div className="flex items-center justify-between">
                  <span className="text-[11px] sm:text-[10px] text-slate-400 block">Margin σ</span>
                  <button
                    type="button"
                    onClick={() => setShowSigmaExplainer(!showSigmaExplainer)}
                    className="text-accent-400 hover:text-accent-300 p-0.5 rounded hover:bg-slate-800 transition-colors"
                    aria-label="What does margin sigma mean?"
                    title="What does margin sigma mean? Click for explainer."
                  >
                    <HelpCircle className="w-3 h-3" />
                  </button>
                </div>
                <span className="font-mono font-bold text-slate-200">9.8 pts</span>

                {/* Localized Compact Popover Card (Not Full Page) */}
                {showSigmaExplainer && (
                  <>
                    <div
                      className="fixed inset-0 z-40 bg-transparent"
                      onClick={() => setShowSigmaExplainer(false)}
                    />
                    <div className="absolute left-0 md:left-full md:ml-3 bottom-full mb-2 md:bottom-auto md:-top-16 z-50 w-72 sm:w-80 bg-surface-raised border border-slate-700 rounded-xl p-3.5 shadow-2xl space-y-2.5 animate-in fade-in zoom-in-95 duration-150 text-slate-200">
                      <div className="flex items-center justify-between border-b border-slate-800 pb-2">
                        <div className="flex items-center gap-1.5 text-xs font-bold text-accent-400">
                          <Calculator className="w-3.5 h-3.5" />
                          <span>Margin σ = 9.8 pts</span>
                        </div>
                        <button
                          onClick={() => setShowSigmaExplainer(false)}
                          className="p-1 rounded text-slate-400 hover:text-white hover:bg-slate-800"
                        >
                          <X className="w-3 h-3" />
                        </button>
                      </div>

                      <p className="text-[11px] text-slate-300 leading-relaxed">
                        Standard deviation of single-game score differentials around expected margin. Converts point margins into game win probabilities:
                      </p>

                      <div className="bg-surface p-2 rounded border border-slate-800 font-mono text-[10.5px] text-violet-400 font-semibold">
                        P(Win) = Φ( Expected_Margin / 9.8 )
                      </div>

                      <div className="space-y-1 font-mono text-[10.5px]">
                        <div className="flex justify-between text-slate-300">
                          <span>Even matchup (0.0 pt):</span>
                          <span className="font-bold text-white">50.0%</span>
                        </div>
                        <div className="flex justify-between text-slate-300">
                          <span>+3.5 pt favorite:</span>
                          <span className="font-bold text-white">63.9%</span>
                        </div>
                        <div className="flex justify-between text-slate-300">
                          <span>+6.0 pt favorite:</span>
                          <span className="font-bold text-white">73.0%</span>
                        </div>
                        <div className="flex justify-between text-slate-300">
                          <span>+10.0 pt favorite:</span>
                          <span className="font-bold text-white">84.6%</span>
                        </div>
                      </div>
                    </div>
                  </>
                )}
              </div>

              <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50">
                <span className="text-[11px] sm:text-[10px] text-slate-400 block">Variants</span>
                <span className="font-mono font-bold text-accent-400" title="RAPM, Bottom-Up, Fatigue, Ensemble">4 Blend</span>
              </div>
            </div>
          </div>
        </div>
      </div>

      <div className="pt-4 border-t border-slate-800/80 space-y-2">
        {generatedAt && (
          <div className="flex items-center justify-between text-[11px] sm:text-[10px] text-slate-400 font-mono px-1">
            <span>Updated</span>
            <time dateTime={generatedAt}>{generatedAt.slice(0, 16).replace('T', ' ')} UTC</time>
          </div>
        )}
      </div>
    </div>
  );

  return (
    <>
      <div className="md:hidden sticky top-0 z-40 bg-surface-raised/95 backdrop-blur-md border-b border-slate-800 px-4 py-3 flex items-center justify-between relative">
        <div className="flex items-center gap-2.5">
          <div className="w-9 h-9 rounded-lg overflow-hidden border border-violet-500/30 shadow-md flex-shrink-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={`${BASE_PATH}/sport-icons/wnba.png`} alt="" width={36} height={36} className="w-full h-full object-cover" />
          </div>
          <div className="flex items-center gap-1.5">
            <span className="w-1.5 h-1.5 rounded-full bg-violet-400 shadow-[0_0_8px_#a78bfa]" />
            <span className="font-bold text-sm tracking-wide text-white">
              <span className="text-violet-400">WNBA</span> ANALYTICS
            </span>
          </div>
        </div>
        <button
          onClick={() => setIsOpen(!isOpen)}
          aria-label="Toggle navigation menu"
          aria-expanded={isOpen}
          className="p-2 rounded-lg bg-slate-800 text-slate-300 hover:text-white hover:bg-slate-700 transition-colors"
        >
          {isOpen ? <X className="w-5 h-5" /> : <Menu className="w-5 h-5" />}
        </button>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-violet-400 via-violet-500/40 to-transparent" />
      </div>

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
            aria-label="Navigation menu"
            className="relative w-72 max-w-[85vw] bg-surface-raised border-r border-slate-800 h-full z-10 flex flex-col shadow-2xl"
          >
            <div className="absolute top-3 right-3">
              <button
                onClick={() => setIsOpen(false)}
                aria-label="Close navigation menu"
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
          <a href="/front-office/" aria-label="Front Office home" title="Front Office home" className="block w-9 h-9 rounded-lg overflow-hidden border border-indigo-500/30 flex-shrink-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={`${BASE_PATH}/sport-icons/wnba.png`} alt="" width={36} height={36} className="w-full h-full object-cover" />
          </a>
          <nav aria-label="Main navigation" className="flex-1 min-h-0 overflow-y-auto flex flex-col items-center gap-1 border-t border-slate-800/80 pt-3">
            {groupedNavItems.flatMap((group) => group.items).map((item) => {
              const Icon = item.icon;
              const isActive = isPathActive(item.href);
              const tone = isActive ? 'text-white' : 'text-slate-400 group-hover:text-accent-400';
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
