/**
 * /rotations/<team> page shell (NBA_analytics#298). Header plus four labelled
 * slots, in order: rotation map (W2, #300), insight cards (W4, #301), ranked
 * pairings (#294 step 3) and the explorer (W3, #304). The map slot also holds
 * the game panel (#294 Part 2). The explorer section has id="explorer" so the cards'
 * #explorer links land on it.
 */
import React, { Suspense } from 'react';
import Link from 'next/link';
import type { RotationCardsFile, RotationEstimatesFile, RotationMapFile } from '@/lib/types';
import { NBA_TEAMS_METADATA } from '@/lib/teams';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { ROTATION_DATA_MISSING_MESSAGE } from '@/lib/rotationsConfig';
import { RotationCards } from '@/components/rotations/RotationCards';
import { RotationEstimatesFallback, RotationEstimatesList } from '@/components/rotations/RotationEstimatesList';
import { RotationMap } from '@/components/rotations/RotationMap';
import { RotationGameArea } from '@/components/rotations/RotationGameArea';
import { RotationExplorer, RotationExplorerFallback } from '@/components/rotations/RotationExplorer';

export interface RotationTeamShellProps {
  /** Upper-case team code, e.g. "NYK". */
  team: string;
  /** This team's cards file, or null when it has not been published. */
  cards: RotationCardsFile | null;
  /** This team's map file, or null/omitted when it has not been published. */
  map?: RotationMapFile | null;
  /** This team's estimates file (ranked list), or null/omitted when it has not been published. */
  estimates?: RotationEstimatesFile | null;
  /** Seasons with stint files, newest first (index.json `seasons`), for the explorer. */
  seasons?: readonly string[];
  /** Seasons whose stints file was published with this build; omitted = unknown (the explorer fetches). */
  publishedSeasons?: readonly string[];
}

const slot = 'rounded-xl border border-slate-800 bg-surface-raised/60 p-4 space-y-2';

const SLOTS = [
  { id: 'rotation-map', title: 'Rotation map' },
  { id: 'insight-cards', title: 'Insight cards' },
  { id: 'ranked-pairings', title: 'Ranked pairings' },
  { id: 'explorer', title: 'Explorer' },
] as const;

export function RotationTeamShell({ team, cards, map = null, estimates = null, seasons, publishedSeasons }: RotationTeamShellProps) {
  const meta = NBA_TEAMS_METADATA[team.toUpperCase()];
  const teamName = meta?.fullName ?? team.toUpperCase();

  return (
    <div className="space-y-6">
      <p className="text-sm">
        <Link href="/rotations" className="font-medium text-indigo-400 hover:underline">
          All teams
        </Link>
      </p>
      <header className="flex items-center gap-3">
        <TeamLogo team={team} size="lg" />
        <div>
          <h1 className="text-2xl font-bold text-slate-100"><TeamLink team={team}>{teamName}</TeamLink>: rotations</h1>
          <DataFreshness generatedAt={cards?.generated_at} source={DATA_SOURCES.rotations} testId="rotation-as-of" />
        </div>
      </header>

      {!cards && <p className="text-sm text-slate-300">{ROTATION_DATA_MISSING_MESSAGE}</p>}

      {SLOTS.map((s) => (
        <section
          key={s.id}
          id={s.id === 'explorer' ? 'explorer' : undefined}
          aria-labelledby={`${s.id}-heading`}
          className={slot}
          data-testid={`slot-${s.id}`}
        >
          <h2 id={`${s.id}-heading`} className="text-lg font-semibold text-slate-100">
            {s.title}
          </h2>
          {s.id === 'rotation-map' ? (
            <Suspense fallback={<RotationMap map={map} />}>
              <RotationGameArea map={map} />
            </Suspense>
          ) : s.id === 'insight-cards' ? (
            <RotationCards team={team} cards={cards} />
          ) : s.id === 'ranked-pairings' ? (
            <Suspense fallback={<RotationEstimatesFallback />}>
              <RotationEstimatesList estimates={estimates} />
            </Suspense>
          ) : (
            <Suspense fallback={<RotationExplorerFallback published={publishedSeasons} />}>
              <RotationExplorer
                team={team}
                seasons={seasons}
                publishedSeasons={publishedSeasons}
                floors={cards?.floors ?? null}
              />
            </Suspense>
          )}
        </section>
      ))}
    </div>
  );
}
