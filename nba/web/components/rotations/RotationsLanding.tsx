/**
 * /rotations landing (NBA_analytics#298): one tile per team. Pilot-active teams
 * link to their rotation page; the rest say "pilot: coming later" with no link.
 */
import React from 'react';
import Link from 'next/link';
import { NBA_TEAMS_METADATA } from '@/lib/teams';
import { TeamLogo } from '@/components/TeamLogo';
import { ROTATION_DATA_MISSING_MESSAGE, rotationTeamSlug } from '@/lib/rotationsConfig';

export interface RotationsLandingProps {
  /** Lower-case slugs of the pilot-active teams (from index.json, or the fallback constant). */
  pilotSlugs: readonly string[];
  /** False when rotations/index.json has not been published yet. */
  dataPublished: boolean;
}

const tileBase =
  'flex items-center gap-3 rounded-xl border border-slate-800 bg-surface-raised/60 p-3 border-l-4';

export function RotationsLanding({ pilotSlugs, dataPublished }: RotationsLandingProps) {
  const active = new Set(pilotSlugs);
  const teams = Object.values(NBA_TEAMS_METADATA).sort((a, b) => a.fullName.localeCompare(b.fullName));

  return (
    <div className="space-y-6">
      <header className="space-y-2">
        <h1 className="text-2xl font-bold text-slate-100">Rotation analysis</h1>
        <p className="text-sm text-slate-300 max-w-3xl">
          How each team&apos;s lineups and pairings perform together. The pilot covers two teams
          while the method and layout settle; the rest follow after a review.
        </p>
        <p className="text-sm">
          <Link href="/rotations/methodology" className="font-medium text-indigo-400 hover:underline">
            How the rotation analysis works
          </Link>
        </p>
        {!dataPublished && <p className="text-sm text-slate-400">{ROTATION_DATA_MISSING_MESSAGE}</p>}
      </header>

      <ul aria-label="Teams" className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3" data-testid="rotation-team-tiles">
        {teams.map((team) => {
          const slug = rotationTeamSlug(team.abbr);
          const isActive = active.has(slug);
          const body = (
            <>
              <TeamLogo team={team.abbr} size="md" />
              <span className="min-w-0">
                <span className="block font-semibold text-slate-100">{team.fullName}</span>
                <span className="block text-xs text-slate-400">
                  {isActive ? 'Pilot team: view rotations' : 'pilot: coming later'}
                </span>
              </span>
            </>
          );
          return (
            <li key={team.abbr} data-testid="rotation-team-tile" data-team={team.abbr}>
              {isActive ? (
                <Link
                  href={`/rotations/${slug}`}
                  className={`${tileBase} hover:bg-slate-800/60 transition-colors`}
                  style={{ borderLeftColor: team.colors.primary }}
                >
                  {body}
                </Link>
              ) : (
                <div className={`${tileBase} opacity-90`} style={{ borderLeftColor: team.colors.primary }}>
                  {body}
                </div>
              )}
            </li>
          );
        })}
      </ul>
    </div>
  );
}
