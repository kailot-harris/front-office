'use client';

import Link from 'next/link';
import type { MouseEvent, ReactNode } from 'react';
import { NFL_TEAMS_METADATA } from '@/lib/teams';

/** ESPN-style codes some payloads use for the nflverse codes the team pages are built on. */
const ALIASES: Record<string, string> = { LAR: 'LA', WSH: 'WAS', JAC: 'JAX' };

/**
 * Canonical team code for a page link (the nflverse code in team_epa_profiles.json), or
 * null when the code is not a club (e.g. "AFC", a blank or a free-agent placeholder).
 */
export function teamPageCode(team: string | null | undefined): string | null {
  if (!team) return null;
  const up = team.toUpperCase();
  const code = ALIASES[up] ?? up;
  return NFL_TEAMS_METADATA[code] ? code : null;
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
