import React from 'react';
import { promises as fs } from 'fs';
import path from 'path';
import { MomentumMethodology } from '@/components/MomentumMethodology';
import type { MomentumMethodologyPayload } from '@/lib/momentumMethodologyTypes';
import { TeamClutchMethodology } from '@/components/TeamClutchMethodology';
import { readTeamClutch } from '@/lib/teamClutchData';
import { TeamShotQualityMethodology } from '@/components/TeamShotQualityMethodology';
import { readTeamShotQuality } from '@/lib/teamShotQualityData';
import { ScheduleDifficultyMethodology } from '@/components/ScheduleDifficultyMethodology';
import { readScheduleDifficulty } from '@/lib/scheduleDifficultyData';

async function getMethodology(): Promise<MomentumMethodologyPayload | null> {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'momentum_methodology.json');
    return JSON.parse(await fs.readFile(filePath, 'utf8')) as MomentumMethodologyPayload;
  } catch (error) {
    console.error('Error reading momentum_methodology.json:', error);
    return null;
  }
}

export const metadata = {
  title: 'Momentum Board Methodology | NBA Quantitative Analytics',
  description:
    'How the NBA Momentum Board was tested: every momentum measure tried, kept or discarded, the validation protocol and the blend-weights result, read from the study results file.',
};

export default async function MomentumMethodologyPage() {
  const data = await getMethodology();
  // Team clutch method (front-office#326) comes from the board file, not the pinned study file.
  const clutch = readTeamClutch();
  // Rolling shot quality method (front-office#327), also from the board file.
  const shotQuality = readTeamShotQuality();
  // Look-ahead schedule difficulty method (front-office#328), also from the board file.
  const schedule = readScheduleDifficulty();
  return (
    <div className="container mx-auto max-w-7xl space-y-6 px-4 py-8">
      {data ? (
        <MomentumMethodology data={data} />
      ) : (
        <div className="space-y-2">
          <h1 className="text-2xl font-bold text-slate-100">Momentum Board: methodology and everything we tested</h1>
          <p className="text-sm text-slate-400">The study results are unavailable right now.</p>
        </div>
      )}
      {clutch?.methods ? <TeamClutchMethodology methods={clutch.methods} league={clutch.block.league} /> : null}
      {shotQuality?.methods ? (
        <TeamShotQualityMethodology methods={shotQuality.methods} league={shotQuality.block.league} />
      ) : null}
      {schedule?.methods ? <ScheduleDifficultyMethodology methods={schedule.methods} block={schedule.block} /> : null}
    </div>
  );
}
