import React from 'react';
import { promises as fs } from 'fs';
import path from 'path';
import { PlayerDnaProfile } from '@/lib/playerDnaTypes';
import { PlayerDnaClient } from '@/components/PlayerDnaClient';
import { RapmSeasonWindow, splitSeasonPayload } from '@/lib/seasonWindow';

async function getPlayerDnaProfiles(): Promise<{ profiles: PlayerDnaProfile[]; seasonWindow: RapmSeasonWindow | null }> {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'player_dna_profiles.json');
    const fileContents = await fs.readFile(filePath, 'utf8');
    return splitSeasonPayload<PlayerDnaProfile, RapmSeasonWindow>(JSON.parse(fileContents));
  } catch (error) {
    console.error('Error reading player_dna_profiles.json:', error);
    return { profiles: [], seasonWindow: null };
  }
}

export const metadata = {
  title: 'Play Style & Similar Players | NBA Quantitative Analytics',
  description: 'Play style profiles: 15-dimensional player skill vectors, archetypes, and the most similar players from the same season.',
};

export default async function PlayerDnaPage() {
  const { profiles, seasonWindow } = await getPlayerDnaProfiles();

  return (
    <div className="container mx-auto px-4 py-8 max-w-7xl">
      <PlayerDnaClient initialProfiles={profiles} seasonWindow={seasonWindow} />
    </div>
  );
}
