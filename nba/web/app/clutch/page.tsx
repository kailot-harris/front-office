import React from 'react';
import { promises as fs } from 'fs';
import path from 'path';
import { ClutchProfile } from '@/lib/clutchTypes';
import { ClutchClient } from '@/components/ClutchClient';
import { SeasonWindow, splitSeasonPayload } from '@/lib/seasonWindow';

async function getClutchProfiles(): Promise<{
  profiles: ClutchProfile[];
  seasonWindow: SeasonWindow | null;
  minDefGames: number;
}> {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'clutch_leverage_metrics.json');
    const raw = JSON.parse(await fs.readFile(filePath, 'utf8'));
    const { profiles, seasonWindow } = splitSeasonPayload<ClutchProfile>(raw);
    return {
      profiles,
      seasonWindow,
      minDefGames: typeof raw.minDefGames === 'number' ? raw.minDefGames : 5,
    };
  } catch (error) {
    console.error('Error reading clutch_leverage_metrics.json:', error);
    return { profiles: [], seasonWindow: null, minDefGames: 5 };
  }
}

export const metadata = {
  title: 'True Clutch & Leverage Creation Index | NBA Quantitative Analytics',
  description: 'Unassisted Shot Creation Index (USCI), clutch True Shooting %, and late-game win probability added.',
};

export default async function ClutchPage() {
  const { profiles, seasonWindow, minDefGames } = await getClutchProfiles();

  return (
    <div className="container mx-auto px-4 py-8 max-w-7xl">
      <ClutchClient
        initialProfiles={profiles}
        seasonWindow={seasonWindow}
        minDefGames={minDefGames}
      />
    </div>
  );
}
