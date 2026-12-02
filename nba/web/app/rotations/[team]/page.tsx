import React from 'react';
import { notFound } from 'next/navigation';
import { RotationTeamShell } from '@/components/rotations/RotationTeamShell';
import { getRotationPilotSlugs, readRotationCards, readRotationMap } from '@/lib/rotationsData';
import { NBA_TEAMS_METADATA } from '@/lib/teams';

// Static export: only the pilot teams are prerendered.
export const dynamicParams = false;

export async function generateStaticParams(): Promise<{ team: string }[]> {
  const slugs = await getRotationPilotSlugs();
  return slugs.map((team) => ({ team }));
}

export function generateMetadata({ params }: { params: { team: string } }) {
  const name = NBA_TEAMS_METADATA[params.team.toUpperCase()]?.fullName ?? params.team.toUpperCase();
  return {
    title: `${name} Rotations | NBA Analytics`,
    description: `Rotation analysis for the ${name}: rotation map, checked pairing findings and an explorer.`,
  };
}

export default async function RotationTeamPage({ params }: { params: { team: string } }) {
  const team = params.team.toUpperCase();
  if (!NBA_TEAMS_METADATA[team]) notFound();
  // Only this team's files are read.
  const cards = await readRotationCards(params.team.toLowerCase());
  const map = await readRotationMap(params.team.toLowerCase());
  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8">
      <RotationTeamShell team={team} cards={cards} map={map} />
    </div>
  );
}
