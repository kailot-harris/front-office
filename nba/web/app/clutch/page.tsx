import React from 'react';
import { promises as fs } from 'fs';
import path from 'path';
import { ClutchProfile } from '@/lib/clutchTypes';
import { ClutchClient } from '@/components/ClutchClient';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import { SeasonWindow, splitSeasonPayload } from '@/lib/seasonWindow';

async function getClutchProfiles(): Promise<{
  profiles: ClutchProfile[];
  seasonWindow: SeasonWindow | null;
  minDefGames: number;
  standardScores: StandardScoresBlock | null;
}> {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'clutch_leverage_metrics.json');
    const raw = JSON.parse(await fs.readFile(filePath, 'utf8'));
    const { profiles, seasonWindow } = splitSeasonPayload<ClutchProfile>(raw);
    return {
      profiles,
      seasonWindow,
      minDefGames: typeof raw.minDefGames === 'number' ? raw.minDefGames : 5,
      // ZS-1 block (front-office#383): statuses and peer counts for the score switcher.
      standardScores: raw && typeof raw === 'object' && raw.standard_scores ? (raw.standard_scores as StandardScoresBlock) : null,
    };
  } catch (error) {
    console.error('Error reading clutch_leverage_metrics.json:', error);
    return { profiles: [], seasonWindow: null, minDefGames: 5, standardScores: null };
  }
}

export const metadata = {
  title: 'True Clutch & Leverage Creation Index | NBA Quantitative Analytics',
  description: 'Unassisted Shot Creation Index (USCI), clutch True Shooting %, and late-game win probability added.',
};

export default async function ClutchPage() {
  const { profiles, seasonWindow, minDefGames, standardScores } = await getClutchProfiles();

  return (
    <div className="container mx-auto px-4 py-8 max-w-7xl">
      <ClutchClient
        initialProfiles={profiles}
        seasonWindow={seasonWindow}
        minDefGames={minDefGames}
        standardScores={standardScores}
      />
    </div>
  );
}
