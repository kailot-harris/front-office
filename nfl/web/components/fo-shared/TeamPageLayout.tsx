/**
 * Team page layout for /<sport>/teams/[team]/ (front-office spec 2026-12-08,
 * decisions 5, 8 and 17).
 *
 * The sport's page builds the sections from payloads it already publishes and passes
 * only the ones that have data; a section with null/undefined content is left out,
 * never shown empty. Order is fixed: standing, schedule, roster, cap, coach, rotations.
 *
 * SYNCED FILE: source front-office/fo-shared-ui/, copied by
 * front-office/scripts/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import Link from 'next/link';
import type { ReactNode } from 'react';

/** One page section. Sections without data are left out, never shown empty. */
export interface TeamPageSection {
  id: 'standing' | 'schedule' | 'roster' | 'cap' | 'coach' | 'rotations';
  title: string;
  content: ReactNode;
}

export interface TeamPageLayoutProps {
  /** Team code as used in the route, e.g. "BOS". */
  team: string;
  teamName: string;
  /** Optional logo element, rendered before the name. */
  logo?: ReactNode;
  /** Optional one-line context under the name (conference, record). */
  subtitle?: ReactNode;
  /** Optional link back to the team list (app-relative, e.g. "/teams"; Link adds the basePath). */
  backHref?: string;
  sections: TeamPageSection[];
}

const ORDER: TeamPageSection['id'][] = ['standing', 'schedule', 'roster', 'cap', 'coach', 'rotations'];

const LAYOUT_CSS = `
.fo-team-page{display:flex;flex-direction:column;gap:var(--fo-space-6);color:var(--fo-text);font-family:var(--fo-font-sans)}
.fo-team-head{display:flex;align-items:center;gap:var(--fo-space-3)}
.fo-team-name{margin:0;font-size:var(--fo-text-2xl);font-weight:var(--fo-weight-bold);line-height:1.2}
.fo-team-sub{margin-top:var(--fo-space-1);font-size:var(--fo-text-sm);color:var(--fo-text-muted)}
.fo-team-back{font-size:var(--fo-text-sm);color:var(--fo-text-muted);text-decoration:underline;text-underline-offset:2px}
.fo-team-section{border:1px solid var(--fo-border);border-radius:var(--fo-radius-lg);background:var(--fo-surface-raised);
  padding:var(--fo-space-4)}
.fo-team-section h2{margin:0 0 var(--fo-space-3);font-size:var(--fo-text-lg);font-weight:var(--fo-weight-bold)}
`;

export function TeamPageLayout({
  team,
  teamName,
  logo,
  subtitle,
  backHref,
  sections,
}: TeamPageLayoutProps): JSX.Element {
  const shown = sections
    .filter((s) => s.content !== null && s.content !== undefined && s.content !== false)
    .sort((a, b) => ORDER.indexOf(a.id) - ORDER.indexOf(b.id));
  return (
    <article className="fo-team-page" data-testid="team-page" data-team={team}>
      <style dangerouslySetInnerHTML={{ __html: LAYOUT_CSS }} />
      {backHref ? (
        <Link className="fo-team-back" href={backHref}>
          All teams
        </Link>
      ) : null}
      <header className="fo-team-head">
        {logo}
        <div>
          <h1 className="fo-team-name">{teamName}</h1>
          {subtitle ? <div className="fo-team-sub">{subtitle}</div> : null}
        </div>
      </header>
      {shown.map((s) => (
        <section
          key={s.id}
          className="fo-team-section"
          aria-labelledby={`team-section-${s.id}`}
          data-testid={`team-section-${s.id}`}
        >
          <h2 id={`team-section-${s.id}`}>{s.title}</h2>
          {s.content}
        </section>
      ))}
    </article>
  );
}

export default TeamPageLayout;
