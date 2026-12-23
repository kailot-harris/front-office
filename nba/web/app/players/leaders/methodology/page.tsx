import React from 'react';
import { promises as fs } from 'fs';
import path from 'path';
import { LeaderMethodology } from '@/components/LeaderMethodology';
import type { LeaderMethodologyPayload } from '@/lib/leaderMethodologyTypes';
import type { StandardScoresBlock } from '@/lib/types';
import type { PlayerLeadersWithScores } from '@/lib/standardScoreDisplay';
import type { StandardScoresMethodologyData, WindowsMethodologyData } from '@/components/LeaderMethodology';

async function getLeaderMethodology(): Promise<LeaderMethodologyPayload | null> {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'leader_methodology.json');
    return JSON.parse(await fs.readFile(filePath, 'utf8')) as LeaderMethodologyPayload;
  } catch (error) {
    console.error('Error reading leader_methodology.json:', error);
    return null;
  }
}

async function readJson<T>(file: string): Promise<T | null> {
  try {
    return JSON.parse(await fs.readFile(path.join(process.cwd(), 'public', 'data', file), 'utf8')) as T;
  } catch (error) {
    console.error(`Error reading ${file}:`, error);
    return null;
  }
}

/**
 * The two published ZS-1 blocks the Players hub uses (front-office#383): the leader
 * cards' (player_leaders.json) and the projections' sidecar. Read at build time; the
 * percentile section lists every stat in them and types no figure by hand.
 */
async function getStandardScores(leaders: PlayerLeadersWithScores | null): Promise<StandardScoresMethodologyData | null> {
  const projections = await readJson<{ standard_scores?: StandardScoresBlock }>(
    'projections_season_players.standard_scores.json',
  );
  const leadersBlock = leaders?.standard_scores ?? null;
  const projectionsBlock = projections?.standard_scores ?? null;
  if (!leadersBlock && !projectionsBlock) return null;
  return {
    leaders: leaders ? { cards: leaders.cards ?? [], block: leadersBlock } : null,
    projections: projectionsBlock,
  };
}

/** Section 10: the game windows' rules and per-window reliability, from player_leaders.json. */
function getWindows(leaders: PlayerLeadersWithScores | null): WindowsMethodologyData | null {
  const methods = leaders?.methods?.windows;
  if (!leaders || !methods || !leaders.windows?.length) return null;
  return {
    methods,
    windows: leaders.windows,
    cards: (leaders.cards ?? []).map((c) => ({ key: c.key, label: c.label })),
  };
}

export const metadata = {
  title: 'League Leaders Methodology | NBA Quantitative Analytics',
  description:
    'How qualifying minimums for the NBA League Leaders panel were set from the split-half and rest-of-season reliability study.',
};

export default async function LeaderMethodologyPage() {
  const [data, leaders] = await Promise.all([
    getLeaderMethodology(),
    readJson<PlayerLeadersWithScores>('player_leaders.json'),
  ]);
  const standardScores = await getStandardScores(leaders);
  const windows = getWindows(leaders);
  return (
    <div className="container mx-auto max-w-7xl space-y-6 px-4 py-8">
      {data ? (
        <LeaderMethodology data={data} standardScores={standardScores} windows={windows} />
      ) : (
        <div className="space-y-2">
          <h1 className="text-2xl font-bold text-slate-100">League Leaders Methodology: Qualifying Minimums</h1>
          <p className="text-sm text-slate-400">The leader methodology data is unavailable right now.</p>
        </div>
      )}
    </div>
  );
}
