import React from 'react';
import { promises as fs } from 'fs';
import path from 'path';
import { DefensiveProfile } from '@/lib/defenseTypes';
import { DefenseClient } from '@/components/DefenseClient';
import { RapmSeasonWindow, splitSeasonPayload } from '@/lib/seasonWindow';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import { readAllTeamShotDefence, readTeamShotDefenceIndex } from '@/lib/teamShotDefenceData';

async function getDefensiveProfiles(): Promise<{
  profiles: DefensiveProfile[];
  seasonWindow: RapmSeasonWindow | null;
  standardScores: StandardScoresBlock | null;
}> {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'defensive_metrics.json');
    const raw = JSON.parse(await fs.readFile(filePath, 'utf8'));
    // ZS-1 block (front-office#383): statuses and peer counts for the score switcher.
    const standardScores = raw && typeof raw === 'object' && raw.standard_scores ? (raw.standard_scores as StandardScoresBlock) : null;
    return { ...splitSeasonPayload<DefensiveProfile, RapmSeasonWindow>(raw), standardScores };
  } catch (error) {
    console.error('Error reading defensive_metrics.json:', error);
    return { profiles: [], seasonWindow: null, standardScores: null };
  }
}

export const metadata = {
  title: 'Defensive Versatility & Coverage Matrix | NBA Quantitative Analytics',
  description: 'Shannon entropy positional versatility, rim deterrence residuals, and screen navigation metrics.',
};

export default async function DefensePage() {
  const { profiles, seasonWindow, standardScores } = await getDefensiveProfiles();
  // Team defensive shot chart (front-office#337): read at build time; missing files show a note in its tab.
  const teamShotIndex = readTeamShotDefenceIndex();
  const teamShotTeams = readAllTeamShotDefence(teamShotIndex);

  return (
    <div className="container mx-auto px-4 py-8 max-w-7xl">
      <DefenseClient
        initialProfiles={profiles}
        seasonWindow={seasonWindow}
        standardScores={standardScores}
        teamShotIndex={teamShotIndex}
        teamShotTeams={teamShotTeams}
      />
    </div>
  );
}
