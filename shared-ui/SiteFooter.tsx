'use client';

/**
 * The footer of every sport site (NBA_analytics#645): the site sentence, four links, a
 * site map with one button per sport, and two keyboard hints on desktop.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 * Import it by path, '@/components/fo-shared/SiteFooter'.
 *
 * The current sport's hubs come from its own lib/foSportConfig.ts. The other three come
 * from the `hubs` block of nav/switcher.json, fetched at runtime, so that a hub change in
 * one sport is not a release in the other three. No hub link is written in this file; if
 * the table cannot be read, each other sport still links to its home page.
 *
 *   <SiteFooter config={SPORT_CONFIG} siteBase={process.env.PAGES_BASE_PATH ?? ''}>
 *     <FoThemeSwitcher />
 *   </SiteFooter>
 *
 * Links are plain <a>: next/link would add this sport's basePath to the other sports.
 */
import React, { useEffect, useId, useState, type ReactNode } from 'react';
import { FOOTER_LINKS, FOOTER_SENTENCE } from './footerContent';
import type { HubConfig } from './hubConfig';

type Sport = HubConfig['sport'];
type HubLink = { label: string; path: string };

const SPORTS: readonly { slug: Sport; label: string }[] = [
  { slug: 'nfl', label: 'NFL' },
  { slug: 'nba', label: 'NBA' },
  { slug: 'wnba', label: 'WNBA' },
  { slug: 'mlb', label: 'MLB' },
];

/** The `hubs` block of the table, or {} for anything that does not look like one. */
function hubsFrom(table: unknown): Partial<Record<Sport, HubLink[]>> {
  const hubs = (table as { hubs?: Record<string, unknown> } | null)?.hubs;
  const out: Partial<Record<Sport, HubLink[]>> = {};
  for (const { slug } of SPORTS) {
    const rows = hubs?.[slug];
    if (!Array.isArray(rows)) continue;
    out[slug] = rows.filter(
      (r): r is HubLink => typeof r?.label === 'string' && typeof r?.path === 'string' && r.path.startsWith('/'),
    );
  }
  return out;
}

const CSS = `
.fo-ft { border-top: 1px solid var(--fo-border); padding: 1.25rem 1rem 1.5rem; display: flex; flex-direction: column;
  align-items: center; gap: 0.6rem; text-align: center; color: var(--fo-text-muted); font-size: 0.875rem; line-height: 1.5; }
.fo-ft-line, .fo-ft-keys, .fo-ft-links, .fo-ft-hubs { margin: 0; padding: 0; }
.fo-ft-links, .fo-ft-hubs { list-style: none; display: flex; flex-wrap: wrap; justify-content: center; gap: 0.15rem 1.1rem; }
.fo-ft-hubs[hidden] { display: none; }
.fo-ft-line { max-width: 34rem; color: var(--fo-text); }
.fo-ft-links a, .fo-ft-hubs a { display: inline-block; min-height: 24px; color: var(--fo-accent-text, var(--fo-text)); text-underline-offset: 2px; }
.fo-ft-links a:hover, .fo-ft-hubs a:hover { text-decoration: underline; }
.fo-ft-map { display: flex; flex-direction: column; align-items: center; gap: 0.5rem; }
.fo-ft-sports { display: flex; flex-wrap: wrap; justify-content: center; gap: 0.5rem; }
.fo-ft-sports button { min-height: 32px; min-width: 4rem; padding: 0.25rem 0.75rem; border: 1px solid var(--fo-border);
  border-radius: 0.5rem; background: var(--fo-surface-raised); color: var(--fo-text); font: inherit; font-weight: 600; cursor: pointer; }
.fo-ft-sports button[aria-expanded="true"] { border-color: var(--fo-accent); box-shadow: inset 0 -3px 0 var(--fo-accent); }
.fo-ft-links a:focus-visible, .fo-ft-hubs a:focus-visible, .fo-ft-sports button:focus-visible {
  outline: 2px solid var(--fo-focus, var(--fo-accent)); outline-offset: 2px; }
.fo-ft-keys { display: none; font-size: 0.8125rem; }
.fo-ft-keys kbd { font-family: inherit; border: 1px solid var(--fo-border); border-radius: 0.25rem; padding: 0 0.35rem; color: var(--fo-text); }
@media (min-width: 768px) and (hover: hover) { .fo-ft-keys { display: flex; gap: 1.25rem; } }
`;

export interface SiteFooterProps {
  /** This sport's lib/foSportConfig.ts. */
  config: HubConfig;
  /** The site root (PAGES_BASE_PATH), without this sport's /nba part. '' on a root deploy. */
  siteBase: string;
  /** Drawn at the end of the footer. */
  children?: ReactNode;
}

export function SiteFooter({ config, siteBase, children }: SiteFooterProps) {
  const [open, setOpen] = useState<Sport | null>(null);
  const [others, setOthers] = useState<Partial<Record<Sport, HubLink[]>>>({});
  const id = useId();

  // Closed in the exported HTML; a wide screen then opens the current sport.
  useEffect(() => {
    if (window.matchMedia?.('(min-width: 768px)').matches) setOpen(config.sport);
  }, [config.sport]);

  useEffect(() => {
    let live = true;
    fetch(`${siteBase}/nav/switcher.json`)
      // Read the body on an error status too: an unread body leaves the request open.
      .then((r) => (r.ok ? r.json() : r.text().then(() => null)))
      .then((table) => {
        if (live) setOthers(hubsFrom(table));
      })
      .catch(() => {});
    return () => {
      live = false;
    };
  }, [siteBase]);

  const own: HubLink[] = config.hubs.map((h) => ({ label: h.label, path: h.tabs[0].href }));
  const href = (slug: Sport, path: string) => `${siteBase}/${slug}${path === '/' ? '/' : `${path}/`}`;

  return (
    <footer className="fo-ft">
      <style dangerouslySetInnerHTML={{ __html: CSS }} />
      <p className="fo-ft-line">{FOOTER_SENTENCE}</p>
      <nav aria-label="About this site">
        <ul className="fo-ft-links">
          {FOOTER_LINKS.map((l) => (
            <li key={l.label}>
              {l.url ? (
                <a href={l.url} target="_blank" rel="noopener noreferrer">
                  {l.label}
                </a>
              ) : (
                <a href={`${siteBase}${l.path}`} type={l.type}>
                  {l.label}
                </a>
              )}
            </li>
          ))}
        </ul>
      </nav>
      <nav className="fo-ft-map" aria-label="Site map">
        <div className="fo-ft-sports">
          {SPORTS.map((s) => (
            <button
              key={s.slug}
              type="button"
              aria-expanded={open === s.slug}
              aria-controls={`${id}-${s.slug}`}
              onClick={() => setOpen(open === s.slug ? null : s.slug)}
            >
              {s.label}
            </button>
          ))}
        </div>
        {SPORTS.map((s) => (
          <ul key={s.slug} className="fo-ft-hubs" id={`${id}-${s.slug}`} hidden={open !== s.slug}>
            <li>
              <a href={href(s.slug, '/')}>{s.label} home</a>
            </li>
            {((s.slug === config.sport ? own : others[s.slug]) ?? []).map((h) => (
              <li key={h.label}>
                <a href={href(s.slug, h.path)}>{h.label}</a>
              </li>
            ))}
          </ul>
        ))}
      </nav>
      <p className="fo-ft-keys">
        <span>
          <kbd>/</kbd> Search
        </span>
        <span>
          <kbd>Esc</kbd> Close panel
        </span>
      </p>
      {children}
    </footer>
  );
}
