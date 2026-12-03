import React from 'react';
import { promises as fs } from 'fs';
import path from 'path';
import { ClutchMethodology } from '@/components/ClutchMethodology';
import { ClutchProfile } from '@/lib/clutchTypes';
import { SeasonWindow, splitSeasonPayload } from '@/lib/seasonWindow';

interface ClutchPayloadMeta {
  seasonWindow: SeasonWindow | null;
  minDefGames: number | null;
  medianTeamGames: number | null;
}

async function getClutchMeta(): Promise<ClutchPayloadMeta> {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'clutch_leverage_metrics.json');
    const raw = JSON.parse(await fs.readFile(filePath, 'utf8'));
    const { seasonWindow } = splitSeasonPayload<ClutchProfile>(raw);
    return {
      seasonWindow,
      minDefGames: typeof raw.minDefGames === 'number' ? raw.minDefGames : null,
      medianTeamGames: typeof raw.medianTeamGames === 'number' ? raw.medianTeamGames : null,
    };
  } catch {
    return { seasonWindow: null, minDefGames: null, medianTeamGames: null };
  }
}

export const metadata = {
  title: 'Clutch Methodology | NBA Quantitative Analytics',
  description:
    'How the clutch window, USCI, three-lens c-dWPA, and Empirical Bayes confidence intervals are calculated.',
};

export default async function ClutchMethodologyPage() {
  const { seasonWindow, minDefGames, medianTeamGames } = await getClutchMeta();

  return (
    <div className="container mx-auto px-4 py-8 max-w-7xl">
      <ClutchMethodology
        seasonWindow={seasonWindow}
        minDefGames={minDefGames}
        medianTeamGames={medianTeamGames}
      />
    </div>
  );
}
