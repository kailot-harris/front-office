import React from 'react';
import { existsSync } from 'fs';
import path from 'path';
import { notFound } from 'next/navigation';
import { RotationTeamShell } from '@/components/rotations/RotationTeamShell';
import {
  getRotationPilotSlugs,
  readRotationCards,
  readRotationEstimates,
  readRotationIndex,
  readRotationMap,
  rotationsDataDir,
} from '@/lib/rotationsData';
import { slimEstimatesFile } from '@/lib/rotationEstimates';
import { ROTATION_EXPLORER_SEASONS_FALLBACK } from '@/lib/rotationSplits';
import { NBA_TEAMS_METADATA } from '@/lib/teams';

// Static export: the teams marked active in index.json (all 30) are prerendered.
export const dynamicParams = false;

export async function generateStaticParams(): Promise<{ team: string }[]> {
  const slugs = await getRotationPilotSlugs();
  return slugs.map((team) => ({ team }));
}

export function generateMetadata({ params }: { params: { team: string } }) {
  const name = NBA_TEAMS_METADATA[params.team.toUpperCase()]?.fullName ?? params.team.toUpperCase();
  return {
    title: `${name} Rotations | NBA Analytics`,
    description: `Rotation analysis for the ${name}: rotation map, checked pairing findings, ranked pairing estimates and an explorer.`,
  };
}

export default async function RotationTeamPage({ params }: { params: { team: string } }) {
  const team = params.team.toUpperCase();
  if (!NBA_TEAMS_METADATA[team]) notFound();
  // Only this team's files are read.
  const cards = await readRotationCards(params.team.toLowerCase());
  const map = await readRotationMap(params.team.toLowerCase());
  // Estimates are read at build time and passed down (static export): the list
  // switches stat and minutes option in the browser without a request.
  const estimatesFile = await readRotationEstimates(params.team.toLowerCase());
  const estimates = estimatesFile ? slimEstimatesFile(estimatesFile) : null;
  const index = await readRotationIndex();
  // The explorer fetches stints files at runtime; it is told at build time
  // which of them were published with this build so a missing season shows
  // the not-published message without a request.
  const seasons = index?.seasons ?? [...ROTATION_EXPLORER_SEASONS_FALLBACK];
  const slug = params.team.toLowerCase();
  const publishedSeasons = seasons.filter((s) =>
    existsSync(path.join(rotationsDataDir(), `${slug}_stints_${s}.json`)),
  );
  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8">
      <RotationTeamShell
        team={team}
        cards={cards}
        map={map}
        estimates={estimates}
        seasons={seasons}
        publishedSeasons={publishedSeasons}
      />
    </div>
  );
}
