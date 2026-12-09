'use client';

import Link from 'next/link';
import type { MouseEvent, ReactNode } from 'react';
import { MLB_TEAMS_METADATA } from '@/lib/teams';

/**
 * Canonical team code for a page link, or null when the code is not a club
 * (e.g. "MLB" for players without a single team). OAK resolves to ATH.
 */
export function teamPageCode(team: string | null | undefined): string | null {
  const meta = team ? MLB_TEAMS_METADATA[team.toUpperCase()] : undefined;
  return meta ? meta.abbr : null;
}

/** App-relative path of a team's page (next/link adds the basePath and trailing slash). */
export function teamPageHref(team: string): string {
  return `/teams/${teamPageCode(team) ?? team.toUpperCase()}`;
}

export interface TeamLinkProps {
  team: string | null | undefined;
  children: ReactNode;
  className?: string;
  title?: string;
}

/**
 * Wraps a team name or logo in a link to the team's page (front-office#286).
 * Unknown codes render the children unlinked. The click does not bubble, so a
 * link inside a selectable row or card follows the link instead of also
 * selecting the row.
 */
export function TeamLink({ team, children, className, title }: TeamLinkProps) {
  const code = teamPageCode(team);
  if (!code) return <>{children}</>;
  return (
    <Link
      href={teamPageHref(code)}
      className={`hover:underline underline-offset-2 ${className ?? ''}`.trim()}
      title={title}
      data-team-link={code}
      onClick={(e: MouseEvent) => e.stopPropagation()}
    >
      {children}
    </Link>
  );
}

export default TeamLink;
