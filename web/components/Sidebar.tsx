'use client';

import React, { useState, useRef, useCallback, useEffect } from 'react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { BASE_PATH } from '@/lib/basePath';
import { useFocusTrap } from '@/lib/useFocusTrap';
import {
  Trophy,
  Users,
  Activity,
  Menu,
  X,
  Calculator,
  CalendarDays,
  Layers,
  HelpCircle,
  ArrowLeft,
  PanelLeftClose,
  PanelLeftOpen,
  type LucideIcon,
} from 'lucide-react';
import type { HubId } from '@/lib/navOrder';
import { SportSwitcher } from '@/components/SportSwitcher';
import { FoModuleIcon } from '@/components/FoModuleIcon';
import { findActiveHub } from '@/components/fo-shared/hubConfig';
import { SPORT_CONFIG } from '@/lib/foSportConfig';

/**
 * Sidebar: the sport's home link plus the five hubs (front-office#270 / #279, spec
 * 2026-12-08 decisions 1-3). Hub contents live in lib/foSportConfig.ts; each hub link
 * goes to its first tab, and the tab bar above each page's h1 (HubTabBar in the layout)
 * reaches the rest. Hub names only: no badges or descriptions.
 *
 * next.config.mjs sets `trailingSlash: true`, so usePathname() returns '/matchups/';
 * findActiveHub strips the trailing slash before comparing.
 */

/** Lucide fallback for each hub, shown when the visitor turns the icon set off. */
const HUB_LUCIDE: Record<HubId, LucideIcon> = {
  today: CalendarDays,
  'standings-playoffs': Trophy,
  players: Users,
  'roster-payroll': Calculator,
  model: Activity,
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

export interface SidebarProps {
  generatedAt?: string;
}

export const Sidebar: React.FC<SidebarProps> = ({ generatedAt }) => {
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

  const activeHubId = findActiveHub(SPORT_CONFIG, pathname ?? '/')?.hub.id;
  const hubs = SPORT_CONFIG.hubs.map((hub) => ({
    id: hub.id,
    label: hub.label,
    href: hub.tabs[0].href,
    ic: hub.icon,
    Icon: HUB_LUCIDE[hub.id],
    isActive: hub.id === activeHubId,
  }));

  const renderNavContent = (idPrefix: string) => (
    <div className="flex flex-col h-full justify-between p-4">
      <div className="space-y-6 flex-1 overflow-y-auto min-h-0">
        {/* #220: back to the Front Office landing. A plain anchor (not Next Link,
            not BASE_PATH) so the sport base path is not prepended. */}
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
        <nav aria-label="Main navigation" className="space-y-3">
          {/* The sport's home page (Standings lives there). */}
          <Link
            href={SPORT_CONFIG.homeHref}
            onClick={() => setIsOpen(false)}
            data-testid="sport-home-link"
            className="flex items-center gap-3 px-2 pt-1 pb-2 border-b border-slate-800/80 rounded-lg hover:bg-slate-800/40 transition-colors"
          >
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
              <p className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 font-mono tracking-tight">2026-2027 Off-Season</p>
            </div>
          </Link>

          {/* The five hubs, by name only. */}
          <ul className="space-y-1">
            {hubs.map(({ id, label, href, ic, Icon, isActive }) => {
              const tone = isActive ? 'text-white' : 'text-slate-400 group-hover:text-accent-400';
              return (
                <li key={id}>
                  <Link
                    href={href}
                    data-hub={id}
                    aria-current={isActive ? 'page' : undefined}
                    onClick={() => setIsOpen(false)}
                    className={`group flex items-center gap-3 px-3 py-2.5 rounded-xl text-sm font-semibold transition-all ${
                      isActive
                        ? 'bg-accent-600 text-white shadow-lg shadow-accent-600/30'
                        : 'text-slate-300 hover:text-white hover:bg-slate-800/60'
                    }`}
                  >
                    <Icon className={`fo-lucide w-5 h-5 flex-shrink-0 ${tone}`} aria-hidden="true" />
                    <FoModuleIcon ic={ic} className={`fo-nav-ic w-5 h-5 flex-shrink-0 ${tone}`} />
                    <span>{label}</span>
                  </Link>
                </li>
              );
            })}
          </ul>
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
                <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 block">Schedule</span>
                <span className="font-mono font-bold text-slate-200">330 Games</span>
              </div>
              <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50">
                <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 block">Simulations</span>
                <span className="font-mono font-bold text-slate-200">1,000 Sims</span>
              </div>

              {/* Margin Sigma with ? Explainer Bubble & Compact Popover */}
              <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50 relative">
                <div className="flex items-center justify-between">
                  <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 block">Margin σ</span>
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
                <span className="font-mono font-bold text-slate-200">14 pts</span>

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
                          <span>Margin σ = 14 pts</span>
                        </div>
                        <button
                          onClick={() => setShowSigmaExplainer(false)}
                          className="p-1 rounded text-slate-400 hover:text-white hover:bg-slate-800"
                        >
                          <X className="w-3 h-3" />
                        </button>
                      </div>

                      <p className="text-[0.6875rem] text-slate-300 leading-relaxed">
                        Standard deviation of single-game score differentials around expected margin. Converts point margins into game win probabilities:
                      </p>

                      <div className="bg-surface p-2 rounded border border-slate-800 font-mono text-[0.65625rem] text-violet-400 font-semibold">
                        P(Win) = Φ( Expected_Margin / 14 )
                      </div>

                      <div className="space-y-1 font-mono text-[0.65625rem]">
                        <div className="flex justify-between text-slate-300">
                          <span>Even matchup (0.0 pt):</span>
                          <span className="font-bold text-white">50.0%</span>
                        </div>
                        <div className="flex justify-between text-slate-300">
                          <span>+3.5 pt favorite:</span>
                          <span className="font-bold text-white">59.9%</span>
                        </div>
                        <div className="flex justify-between text-slate-300">
                          <span>+6.0 pt favorite:</span>
                          <span className="font-bold text-white">66.6%</span>
                        </div>
                        <div className="flex justify-between text-slate-300">
                          <span>+10.0 pt favorite:</span>
                          <span className="font-bold text-white">76.2%</span>
                        </div>
                      </div>
                    </div>
                  </>
                )}
              </div>

              <div className="bg-surface-raised/80 p-2 rounded-lg border border-slate-800/50">
                <span className="text-[0.6875rem] sm:text-[0.625rem] text-slate-400 block">Variants</span>
                <span className="font-mono font-bold text-accent-400" title="Bottom-Up, RAPM, Shot-Quality Fatigue, Style Embeddings (blended into the ensemble)">4 Blend</span>
              </div>
            </div>
          </div>
        </div>
      </div>

      <div className="pt-4 border-t border-slate-800/80 space-y-2">
        {generatedAt && (
          <div className="flex items-center justify-between text-[0.6875rem] sm:text-[0.625rem] text-slate-400 font-mono px-1">
            <span>Updated</span>
            <time dateTime={generatedAt}>{generatedAt.slice(0, 10)}</time>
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
            {hubs.map(({ id, label, href, ic, Icon, isActive }) => {
              const tone = isActive ? 'text-white' : 'text-slate-400 group-hover:text-accent-400';
              return (
                <Link
                  key={id}
                  href={href}
                  data-hub={id}
                  aria-label={label}
                  title={label}
                  aria-current={isActive ? 'page' : undefined}
                  className={`group p-2.5 rounded-xl transition-all ${
                    isActive ? 'bg-accent-600 shadow-lg shadow-accent-600/30' : 'hover:bg-slate-800/60'
                  }`}
                >
                  <Icon className={`fo-lucide w-5 h-5 ${tone}`} aria-hidden="true" />
                  <FoModuleIcon ic={ic} className={`fo-nav-ic w-5 h-5 ${tone}`} />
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
