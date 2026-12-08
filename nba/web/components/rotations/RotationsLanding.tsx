/**
 * /rotations landing (NBA_analytics#298): one tile per team. Teams with live
 * rotation pages link to them; a team that is not active (for example, one
 * whose first build has not published) says "Not published yet" with no link.
 */
import React from 'react';
import Link from 'next/link';
import { NBA_TEAMS_METADATA } from '@/lib/teams';
import { TeamLogo } from '@/components/TeamLogo';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';
import { ROTATION_DATA_MISSING_MESSAGE, rotationTeamSlug } from '@/lib/rotationsConfig';

export interface RotationsLandingProps {
  /** Lower-case slugs of the teams with live pages (`pilot_active` in index.json, or the fallback constant). */
  pilotSlugs: readonly string[];
  /** False when rotations/index.json has not been published yet. */
  dataPublished: boolean;
  /** generated_at of rotations/index.json; no freshness line when absent. */
  generatedAt?: string | null;
}

const tileBase =
  'flex items-center gap-3 rounded-xl border border-slate-800 bg-surface-raised/60 p-3 border-l-4';

export function RotationsLanding({ pilotSlugs, dataPublished, generatedAt = null }: RotationsLandingProps) {
  const active = new Set(pilotSlugs);
  const teams = Object.values(NBA_TEAMS_METADATA).sort((a, b) => a.fullName.localeCompare(b.fullName));

  return (
    <div className="space-y-6">
      <header className="space-y-2">
        <h1 className="text-2xl font-bold text-slate-100">Rotation analysis</h1>
        <DataFreshness generatedAt={generatedAt} source={DATA_SOURCES.rotations} />
        <p className="text-sm text-slate-300 max-w-3xl">
          How each team&apos;s lineups and pairings perform together, for all 30 teams. Pick a team
          to see its rotation map, checked pairing findings and an explorer.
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
                  {isActive ? 'View rotations' : 'Not published yet'}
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
