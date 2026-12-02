import React from 'react';
import { RotationsLanding } from '@/components/rotations/RotationsLanding';
import { pilotSlugsFromIndex, readRotationIndex } from '@/lib/rotationsData';

export const metadata = {
  title: 'Rotation Analysis | NBA Analytics',
  description: 'Team rotation analysis: how lineups and pairings of teammates perform together.',
};

export default async function RotationsPage() {
  const index = await readRotationIndex();
  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8">
      <RotationsLanding pilotSlugs={pilotSlugsFromIndex(index)} dataPublished={index !== null} />
    </div>
  );
}
