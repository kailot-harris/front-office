'use client';

/**
 * Hub tab bar (front-office#270, spec 2026-12-08 decisions 1-3). C1 owns this file.
 *
 * SYNCED FILE: source front-office/fo-shared-ui/, copied by
 * front-office/scripts/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 *
 * - Every page in a hub is one tab; the active tab carries aria-current="page".
 * - A hub with only one tab shows no tab bar.
 * - On narrow screens the bar is one row that scrolls sideways, and the active tab
 *   is scrolled into view (horizontally only, so the page never jumps).
 * - Colours come from the Front Office theme variables, so it follows every sport.
 */
import React, { useEffect, useRef } from 'react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { findActiveHub, type Hub, type HubConfig } from './hubConfig';

export interface HubTabsProps {
  hub: Hub;
  /** href of the active tab. */
  activeHref: string;
}

export function HubTabs({ hub, activeHref }: HubTabsProps): JSX.Element | null {
  const rowRef = useRef<HTMLDivElement>(null);
  const activeRef = useRef<HTMLAnchorElement>(null);

  useEffect(() => {
    const row = rowRef.current;
    const tab = activeRef.current;
    if (!row || !tab || row.scrollWidth <= row.clientWidth) return;
    const target = tab.offsetLeft - (row.clientWidth - tab.offsetWidth) / 2;
    row.scrollLeft = Math.max(0, Math.min(target, row.scrollWidth - row.clientWidth));
  }, [activeHref]);

  if (hub.tabs.length < 2) return null;

  return (
    <nav aria-label={`${hub.label} pages`} data-testid="hub-tabs" data-hub={hub.id}>
      <div
        ref={rowRef}
        className="relative flex gap-1 overflow-x-auto whitespace-nowrap border-b border-slate-800"
        style={{ scrollbarWidth: 'none' }}
      >
        {hub.tabs.map((tab) => {
          const active = tab.href === activeHref;
          return (
            <Link
              key={tab.href}
              href={tab.href}
              ref={active ? activeRef : undefined}
              aria-current={active ? 'page' : undefined}
              className={`-mb-px flex-shrink-0 border-b-2 px-3 py-2 text-sm font-semibold transition-colors ${
                active ? '' : 'border-transparent text-slate-400 hover:text-slate-100'
              }`}
              style={
                active
                  ? { borderBottomColor: 'var(--fo-accent)', color: 'var(--fo-accent-text)' }
                  : undefined
              }
            >
              {tab.label}
            </Link>
          );
        })}
      </div>
    </nav>
  );
}

export interface HubTabBarProps {
  config: HubConfig;
  /** Classes for the wrapper, usually the page container's width and padding. */
  className?: string;
}

/** The tab bar for the current route, or nothing outside a multi-tab hub. */
export function HubTabBar({ config, className }: HubTabBarProps): JSX.Element | null {
  const pathname = usePathname() ?? '/';
  const active = findActiveHub(config, pathname);
  if (!active || active.hub.tabs.length < 2) return null;
  return (
    <div className={className}>
      <HubTabs hub={active.hub} activeHref={active.tab.href} />
    </div>
  );
}

export default HubTabs;
