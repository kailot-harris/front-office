'use client';

import Link from 'next/link';
import type { MouseEvent, ReactNode } from 'react';
import { WNBA_TEAMS_METADATA } from '@/lib/teams';

/** App-relative path of a team's page (next/link adds the basePath and trailing slash). */
export function teamPageHref(team: string): string {
  return `/teams/${team.toUpperCase()}`;
}

export interface TeamLinkProps {
  team: string | null | undefined;
  children: ReactNode;
  className?: string;
  title?: string;
}

/**
 * Wraps a team name or logo in a link to the team's page (front-office#286).
 * Unknown codes (free agents, placeholders) render the children unlinked. The
 * click does not bubble, so a link inside a selectable row or card follows the
 * link instead of also selecting the row.
 */
export function TeamLink({ team, children, className, title }: TeamLinkProps) {
  const code = team?.toUpperCase();
  if (!code || !WNBA_TEAMS_METADATA[code]) return <>{children}</>;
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
