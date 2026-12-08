'use client';

import React, { useEffect, useState } from 'react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import modelDiagnostics from '@/public/data/model_diagnostics.json';
import { normalCdf } from '@/lib/math';
import { FoModuleIcon } from '@/components/FoModuleIcon';

function blendWeightsLabel(): string {
  const weights = (
    modelDiagnostics as { ensemble_weights?: { ridge_massey?: number; elo_dynamic?: number } }
  ).ensemble_weights;
  const values = [weights?.ridge_massey, weights?.elo_dynamic];
  if (!values.every((v): v is number => typeof v === 'number')) return 'not available';
  return values.map((v) => `${(v * 100).toFixed(0)}%`).join('/');
}

function normalWinPct(margin: number, sigma: number): string {
  return `${(normalCdf(margin / sigma) * 100).toFixed(1)}%`;
}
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
  Swords,
  Award,
  Film,
  Zap,
  Briefcase,
  DollarSign,
  Target,
  Dna,
  Flame,
  LayoutGrid,
  ArrowLeft,
  ChevronDown,
  TrendingUp,
  PanelLeftClose,
  PanelLeftOpen,
} from 'lucide-react';
import { BASE_PATH } from '@/lib/basePath';
import { groupNavItems } from '@/lib/navOrder';
import { SportSwitcher } from '@/components/SportSwitcher';
import { LiveWallNavBadge } from '@/components/live/LiveWallPromo';

/**
 * next.config.mjs sets `trailingSlash: true`, so usePathname() returns '/teams/'
 * while the navItems below are written as '/teams'. Comparing them directly meant
 * `isActive` was false on every page except the home page, and no nav item was
 * ever highlighted. Strip the trailing slash from both sides before comparing.
 */
const withoutTrailingSlash = (path: string) =>
  path.length > 1 && path.endsWith('/') ? path.slice(0, -1) : path;

const SIDEBAR_GROUPS_STORAGE_KEY = 'fo-nfl-sidebar-groups';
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

function readStoredGroupState(): Record<string, boolean> {
  if (typeof window === 'undefined') return {};
  try {
    const raw = window.localStorage.getItem(SIDEBAR_GROUPS_STORAGE_KEY);
    if (!raw) return {};
    const parsed: unknown = JSON.parse(raw);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return {};
    const out: Record<string, boolean> = {};
    for (const [key, val] of Object.entries(parsed)) {
      if (typeof val === 'boolean') out[key] = val;
    }
    return out;
  } catch {
    return {};
  }
}

function writeStoredGroupState(state: Record<string, boolean>): void {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.setItem(SIDEBAR_GROUPS_STORAGE_KEY, JSON.stringify(state));
  } catch {
    // Ignore storage errors (private browsing / disabled storage).
  }
}

// Front Office icon-set glyph for each route (lib/fo-icon-sets). NAV_ITEMS itself stays
// unchanged for tools/check_sport_nav_sync.mjs.
const FO_IC: Record<string, string> = {
  '/': 'standings', '/matchups': 'matchups', '/live-wall': 'livewall', '/momentum': 'momentum', '/teams': 'teams',
  '/coaches': 'coaches', '/cap-sheet': 'cap', '/playoffs': 'sim', '/players': 'players',
  '/passing': 'passing', '/player-dna': 'dna', '/clutch': 'clutch', '/variants': 'variants',
  '/diagnostics': 'diagnostics', '/gallery': 'gallery',
};

const NAV_ITEMS = [
  {
    href: '/',
    label: 'Season Standings',
    badge: '32 Teams',
    icon: Trophy,
    desc: 'Win distributions & division races',
  },
  {
    href: '/matchups',
    label: 'Matchups',
    badge: 'Projections',
    icon: Swords,
    desc: 'Projected margins, totals & fatigue',
  },
  {
    href: '/live-wall',
    label: 'Live wall',
    badge: 'In progress',
    icon: LayoutGrid,
    desc: 'Every live game at once, best first',
  },
  {
    href: '/momentum',
    label: 'Momentum Board',
    badge: '3 / 6 / 9 Games',
    icon: TrendingUp,
    desc: 'Who is trending up or down',
  },
  {
    href: '/teams',
    label: 'Team Ratings & EPA',
    badge: 'Ridge + Elo',
    icon: ShieldCheck,
    desc: 'Power ranks & EPA quadrants',
  },
  {
    href: '/coaches',
    label: 'Coaching Staffs',
    badge: 'Staff & Decisions',
    icon: Briefcase,
    desc: 'Decision profiles, aggressive index & tenure',
  },
  {
    href: '/cap-sheet',
    label: 'Payroll & Cap',
    badge: '$301.2M Cap',
    icon: DollarSign,
    desc: 'Positional allocations & top contracts',
  },
  {
    href: '/playoffs',
    label: 'Playoff Simulator',
    badge: '14-Team Field',
    icon: Award,
    desc: 'Tiebreaker logic & bracket sim',
  },
  {
    href: '/players',
    label: 'Player Ratings & Projections',
    badge: 'EPA & CPOE',
    icon: Users,
    desc: 'QB composite & rookie snap ramp',
  },
  {
    href: '/passing',
    label: 'Passing Charts',
    badge: 'Throw Map',
    icon: Target,
    desc: 'NextGenStats throw charts & depth zones',
  },
  {
    href: '/player-dna',
    label: 'Player DNA & Peer Comps',
    badge: 'Radar & Twins',
    icon: Dna,
    desc: 'Empirical skill vectors & radar',
  },
  {
    href: '/clutch',
    label: 'True Clutch Index',
    badge: '4Q Leverage',
    icon: Flame,
    desc: 'High-leverage EPA, CPOE & go-for-it rates',
  },
  {
    href: '/variants',
    label: 'Model Variants',
    badge: '3 Engines',
    icon: BarChart3,
    desc: 'Ridge Massey + Elo ensemble weights',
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
    badge: '17 Animations',
    icon: Film,
    desc: 'Animated races & simulation GIFs',
  },
];

export interface SidebarProps {
  generatedAt?: string;
  /** `season_state` from landing_digest.json; undefined = plain NAV_ORDER (#221). */
  seasonState?: string;
}

export const Sidebar: React.FC<SidebarProps> = ({ generatedAt, seasonState }) => {
  const pathname = usePathname();
  const [isOpen, setIsOpen] = useState(false);
  const [showSigmaExplainer, setShowSigmaExplainer] = useState(false);
  const [manualGroups, setManualGroups] = useState<Record<string, boolean>>({});
  const [collapsed, setCollapsed] = useState(false);

  useEffect(() => {
    setManualGroups(readStoredGroupState());
    setCollapsed(readStoredCollapsed());
  }, []);

  const setDesktopCollapsed = (next: boolean) => {
    setCollapsed(next);
    writeStoredCollapsed(next);
  };

  const navGroups = groupNavItems(NAV_ITEMS, seasonState);
  const currentPath = withoutTrailingSlash(pathname ?? '/');

  const toggleGroup = (groupId: string, hasActiveItem: boolean, currentlyOpen: boolean) => {
    if (hasActiveItem) return;
    setManualGroups((prev) => {
      const next = { ...prev, [groupId]: !currentlyOpen };
      writeStoredGroupState(next);
      return next;
    });
  };

  const renderNavContent = (prefix: string) => (
    <div className="flex flex-col h-full justify-between p-4">
      <div className="space-y-6 flex-1 overflow-y-auto min-h-0">
        {/* #220: link back to the Front Office landing page. A plain <a> (not Link,
            not BASE_PATH) so the sport base path is not prepended. Kept outside
            navItems so the aggregator's nav-sync check does not see it. */}
        <div className="pb-3 border-b border-slate-800/80 flex items-center justify-between gap-2">
          <a
            href="/front-office/"
            data-testid="front-office-home-link"
            className="flex items-center gap-2 px-2 py-1 rounded-lg text-sm font-semibold text-accent-400 hover:text-accent-500 hover:underline transition-colors"
          >
            <ArrowLeft className="w-4 h-4 flex-shrink-0" aria-hidden="true" />
            <span>Front Office home</span>
          </a>
          {prefix === 'desktop' && (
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
        <SportSwitcher current="nfl" />

        {/* Brand Header */}
        <div className="flex items-center gap-3 px-2 pt-1 pb-2 border-b border-slate-800/80">
          <div className="w-11 h-11 rounded-xl overflow-hidden border border-emerald-500/30 shadow-lg shadow-emerald-500/10 flex-shrink-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={`${BASE_PATH}/sport-icons/nfl.png`} alt="" width={44} height={44} className="w-full h-full object-cover" />
          </div>
          <div className="min-w-0">
            <div className="flex items-center gap-1.5">
              <span className="w-1.5 h-1.5 rounded-full bg-emerald-400 shadow-[0_0_8px_#34d399]" />
              <span className="font-space font-bold text-base text-white tracking-wide">
                <span className="text-emerald-400">NFL</span> ANALYTICS
              </span>
            </div>
            <div className="w-full h-[2px] bg-gradient-to-r from-emerald-400 via-emerald-500/40 to-transparent rounded-full mt-1 mb-1" />
            <p className="text-[11px] sm:text-[10px] text-slate-400 font-mono tracking-tight">Season Projections 2026</p>
          </div>
        </div>

        {/* Navigation Links (#230 grouped collapsible sections) */}
        <nav aria-label="Main navigation" className="space-y-3">
          {navGroups.map((group) => {
            const hasActiveItem = group.items.some(
              (item) => withoutTrailingSlash(item.href) === currentPath,
            );
            const isGroupOpen = hasActiveItem || (manualGroups[group.id] ?? group.defaultOpen);
            const panelId = `${prefix}-nav-group-${group.id}`;

            return (
              <div key={group.id} className="space-y-1">
                <button
                  type="button"
                  aria-expanded={isGroupOpen}
                  aria-controls={panelId}
                  onClick={() => toggleGroup(group.id, hasActiveItem, isGroupOpen)}
                  className="w-full flex items-center justify-between px-2 py-1.5 rounded-lg text-[11px] sm:text-[10px] font-bold uppercase tracking-wider text-slate-400 hover:text-slate-200 hover:bg-slate-800/40 font-mono transition-colors"
                >
                  <span>{group.label}</span>
                  <ChevronDown
                    className={`w-3.5 h-3.5 transition-transform duration-150 ${
                      isGroupOpen ? '' : '-rotate-90'
                    }`}
                    aria-hidden="true"
                  />
                </button>
                {isGroupOpen && (
                  <div id={panelId} className="space-y-1">
                    {group.items.map((item) => {
                      const Icon = item.icon;
                      const isActive = withoutTrailingSlash(item.href) === currentPath;
                      return (
                        <Link
                          key={item.href}
                          href={item.href}
                          aria-current={isActive ? 'page' : undefined}
                          onClick={() => setIsOpen(false)}
                          className={`group flex items-start gap-3 px-3 py-2.5 rounded-xl text-sm font-medium transition-all ${
                            isActive
                              ? 'bg-fo-accent text-on-accent shadow-lg shadow-accent-600/30'
                              : 'text-slate-300 hover:text-white hover:bg-slate-800/60'
                          }`}
                        >
                          <Icon
                            className={`fo-lucide w-5 h-5 mt-0.5 flex-shrink-0 ${
                              isActive ? 'text-on-accent' : 'text-slate-400 group-hover:text-emerald-400'
                            }`}
                          />
                          {FO_IC[item.href] && (
                            <FoModuleIcon
                              ic={FO_IC[item.href]}
                              className={`fo-nav-ic w-5 h-5 mt-0.5 flex-shrink-0 ${
                                isActive ? 'text-on-accent' : 'text-slate-400 group-hover:text-emerald-400'
                              }`}
                            />
                          )}
                          <div className="min-w-0 flex-1">
                            <div className="flex items-center justify-between">
                              <span className="font-semibold">
                                {item.label}
                                {/* #305: live-game count, published by whichever live panel is mounted. */}
                                {item.href === '/live-wall' && <LiveWallNavBadge />}
                              </span>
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
                                isActive ? 'text-on-accent' : 'text-slate-500'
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

        {/* Model Spec & Sigma Footer */}
        <div className="bg-surface/70 border border-slate-800/80 rounded-xl p-3.5 space-y-2.5">
          <div className="flex items-center gap-1.5 text-xs font-bold text-amber-400 uppercase tracking-wide">
            <Layers className="w-3.5 h-3.5" />
            <span>Ensemble Spec</span>
          </div>
          <div className="grid grid-cols-2 gap-2 text-xs">
            <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50">
              <span className="text-[11px] sm:text-[10px] text-slate-400 block">Simulations</span>
              <span className="font-mono font-bold text-slate-200">1,000 Sims</span>
            </div>
            <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50">
              <span className="text-[11px] sm:text-[10px] text-slate-400 block">Blend Weights</span>
              <span className="font-mono font-bold text-slate-200">{blendWeightsLabel()}</span>
            </div>

            {/* Margin Sigma with ? Explainer Bubble & Compact Popover */}
            <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50 relative">
              <div className="flex items-center justify-between">
                <span className="text-[11px] sm:text-[10px] text-slate-400 block">Margin σ</span>
                <button
                  type="button"
                  onClick={() => setShowSigmaExplainer(!showSigmaExplainer)}
                  className="min-w-[24px] min-h-[24px] flex items-center justify-center text-amber-400 hover:text-amber-300 rounded hover:bg-slate-800 transition-colors"
                  aria-label="What does margin sigma mean?"
                  title="What does margin sigma mean? Click for explainer."
                >
                  <HelpCircle className="w-3.5 h-3.5" />
                </button>
              </div>
              <span className="font-mono font-bold text-slate-200">{modelDiagnostics.margin_sigma.toFixed(1)} pts</span>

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
                        <Zap className="w-3.5 h-3.5" />
                        <span>Margin σ = {modelDiagnostics.margin_sigma.toFixed(1)} pts</span>
                      </div>
                      <button
                        onClick={() => setShowSigmaExplainer(false)}
                        className="p-1 rounded text-slate-400 hover:text-white hover:bg-slate-800"
                      >
                        <X className="w-3 h-3" />
                      </button>
                    </div>

                    <p className="text-[11px] text-slate-300 leading-relaxed">
                      Standard deviation of single-game score differentials around expected margin. NFL outcomes carry higher variance than basketball, converting point margins into win probabilities:
                    </p>

                    <div className="bg-surface p-2 rounded border border-slate-800 font-mono text-[10.5px] text-emerald-400 font-semibold">
                      P(Win) = Φ( Expected_Margin / {modelDiagnostics.margin_sigma.toFixed(1)} )
                    </div>

                    <div className="space-y-1 font-mono text-[10.5px]">
                      <div className="flex justify-between text-slate-300">
                        <span>Even matchup (0.0 pt):</span>
                        <span className="font-bold text-white">50.0%</span>
                      </div>
                      <div className="flex justify-between text-slate-300">
                        <span>+3.0 pt favorite:</span>
                        <span className="font-bold text-white">{normalWinPct(3, modelDiagnostics.margin_sigma)}</span>
                      </div>
                      <div className="flex justify-between text-slate-300">
                        <span>+7.0 pt favorite:</span>
                        <span className="font-bold text-white">{normalWinPct(7, modelDiagnostics.margin_sigma)}</span>
                      </div>
                      <div className="flex justify-between text-slate-300">
                        <span>+10.0 pt favorite:</span>
                        <span className="font-bold text-white">{normalWinPct(10, modelDiagnostics.margin_sigma)}</span>
                      </div>
                    </div>
                  </div>
                </>
              )}
            </div>

            <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50">
              <span className="text-[11px] sm:text-[10px] text-slate-400 block">HFA</span>
              <span className="font-mono font-bold text-emerald-400">+1.93</span>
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
      <div className="md:hidden sticky top-0 z-40 bg-surface-raised/95 backdrop-blur-md border-b border-slate-800 px-4 py-3 flex items-center justify-between relative">
        <div className="flex items-center gap-2.5">
          <div className="w-9 h-9 rounded-lg overflow-hidden border border-emerald-500/30 shadow-md flex-shrink-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={`${BASE_PATH}/sport-icons/nfl.png`} alt="" width={36} height={36} className="w-full h-full object-cover" />
          </div>
          <div className="flex items-center gap-1.5">
            <span className="w-1.5 h-1.5 rounded-full bg-emerald-400 shadow-[0_0_8px_#34d399]" />
            <span className="font-space font-bold text-sm tracking-tight text-white">
              <span className="text-emerald-400">NFL</span> ANALYTICS
            </span>
            <span className="text-[11px] sm:text-[10px] text-slate-400 font-mono ml-1.5">2026</span>
          </div>
        </div>
        <button
          onClick={() => setIsOpen(!isOpen)}
          aria-label="Toggle navigation menu"
          className="p-2 rounded-lg bg-slate-800 text-slate-300 hover:text-white hover:bg-slate-700 transition-colors"
        >
          {isOpen ? <X className="w-5 h-5" /> : <Menu className="w-5 h-5" />}
        </button>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-emerald-400 via-emerald-500/40 to-transparent" />
      </div>

      {/* Mobile Drawer Overlay */}
      {isOpen && (
        <div className="md:hidden fixed inset-0 z-50 flex">
          <div
            className="fixed inset-0 bg-surface/80 backdrop-blur-sm transition-opacity"
            onClick={() => setIsOpen(false)}
          />
          <div className="relative w-72 max-w-[85vw] bg-surface-raised border-r border-slate-800 h-full z-10 flex flex-col shadow-2xl">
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
          <a href="/front-office/" aria-label="Front Office home" title="Front Office home" className="block w-9 h-9 rounded-lg overflow-hidden border border-emerald-500/30 flex-shrink-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={`${BASE_PATH}/sport-icons/nfl.png`} alt="" width={36} height={36} className="w-full h-full object-cover" />
          </a>
          <nav aria-label="Main navigation" className="flex-1 min-h-0 overflow-y-auto flex flex-col items-center gap-1 border-t border-slate-800/80 pt-3">
            {navGroups.flatMap((group) => group.items).map((item) => {
              const Icon = item.icon;
              const isActive = withoutTrailingSlash(item.href) === currentPath;
              const tone = isActive ? 'text-on-accent' : 'text-slate-400 group-hover:text-emerald-400';
              return (
                <Link
                  key={item.href}
                  href={item.href}
                  aria-label={item.label}
                  title={item.label}
                  aria-current={isActive ? 'page' : undefined}
                  className={`group p-2.5 rounded-xl transition-all ${
                    isActive ? 'bg-fo-accent shadow-lg shadow-accent-600/30' : 'hover:bg-slate-800/60'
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
