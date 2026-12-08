import React, { Suspense } from 'react';
import { RotationsLanding } from '@/components/rotations/RotationsLanding';
import {
  RotationLeagueGrid,
  RotationLeagueGridFallback,
} from '@/components/rotations/RotationLeagueGrid';
import {
  pilotSlugsFromIndex,
  readRotationIndex,
  readRotationLeagueEstimates,
} from '@/lib/rotationsData';
import { payloadGeneratedAt } from '@/lib/dataSources';

export const metadata = {
  title: 'Rotation Analysis | NBA Analytics',
  description: 'Team rotation analysis: how lineups and pairings of teammates perform together.',
};

export default async function RotationsPage() {
  const [index, leagueEstimates] = await Promise.all([
    readRotationIndex(),
    readRotationLeagueEstimates(),
  ]);
  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-10">
      <RotationsLanding
        pilotSlugs={pilotSlugsFromIndex(index)}
        dataPublished={index !== null}
        generatedAt={payloadGeneratedAt(index)}
      />
      <Suspense fallback={<RotationLeagueGridFallback />}>
        <RotationLeagueGrid leagueEstimates={leagueEstimates} />
      </Suspense>
    </div>
  );
}
