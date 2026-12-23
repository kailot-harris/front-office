import { Suspense } from 'react';
import { getPlayersData } from '@/lib/data';
import { PlayersClient } from '@/components/PlayersClient';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { LeagueLeadersPanel, LeagueLeadersPanelStatic } from '@/components/LeagueLeadersPanel';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import { ScoreViewProvider } from '@/components/fo-shared/ScoreViewContext';
import { ScoreViewSwitcher } from '@/components/fo-shared/ScoreViewSwitcher';
import type { PlayerLeadersPayload } from '@/lib/playerLeadersTypes';
import { WpaSeasonSection } from '@/components/wpa/WpaSeasonSection';
import type { PlayerWpaFile, WpaMethodology } from '@/lib/wpaTypes';
import type { StandardScoresBlock } from '@/lib/types';
import fs from 'fs';
import path from 'path';

// League leaders panel (NBA_analytics#254): read at build time; a missing or
// unreadable file shows an "unavailable" note instead of failing the page.
function getPlayerLeaders(): PlayerLeadersPayload | null {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'player_leaders.json');
    return JSON.parse(fs.readFileSync(filePath, 'utf-8')) as PlayerLeadersPayload;
  } catch (error) {
    console.error('Error reading player_leaders.json:', error);
    return null;
  }
}

// Season win probability added (front-office#343): read at build time; a missing
// file shows an "unavailable" note in the section instead of failing the page.
function readDataJson<T>(file: string): T | null {
  try {
    return JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', file), 'utf-8')) as T;
  } catch (error) {
    console.error(`Error reading ${file}:`, error);
    return null;
  }
}

export const metadata = {
  title: 'Player Ratings & Projections',
  description:
    'Projected 2026-2027 games, minutes, points, rebounds, assists, and statistical outlier flags for all 330 active rotation players.',
};

export default function PlayersPage() {
  const players = getPlayersData();
  const leaders = getPlayerLeaders();
  const wpa = readDataJson<PlayerWpaFile>('player_wpa.json');
  const wpaMethodology = readDataJson<WpaMethodology>('wpa_methodology.json');
  // ZS-1 percentile block for the projections (front-office#383); missing file: value only.
  const projectionScores =
    readDataJson<{ standard_scores?: StandardScoresBlock }>('projections_season_players.standard_scores.json')
      ?.standard_scores ?? null;

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div className="relative pb-6">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <h1 className="text-3xl font-black tracking-tight text-white flex items-center gap-3">
              <span><span className="text-orange-400">NBA</span> Player Ratings & Projections</span>
            </h1>
            <DataFreshness generatedAt={payloadGeneratedAt(leaders)} source={DATA_SOURCES.players} className="mt-1" />
            <p className="text-slate-400 text-sm mt-1">
              Projected 2026-2027 Games, MPG, Points, Rebounds, Assists, and Statistical Outlier markers (|z| ≥ 2).
            </p>
          </div>
        </div>
        <div className="w-full h-[2px] bg-gradient-to-r from-orange-400 via-orange-500/40 to-transparent mt-4" />
      </div>

      {/* One Raw / Percentile / z-score view for the leaders, the table and the player panel
          (front-office#383); the switcher sits once, at the top of the hub content. */}
      <ScoreViewProvider>
      {/* One player panel for the leaders and the table (?player=<id>, front-office#285). */}
      <PlayerDetailProvider>
        <div className="space-y-6">
          <ScoreViewSwitcher />

          {/* ?window= (last 5 / 9 / 18 games) is read with useSearchParams, so the panel sits in a
              Suspense boundary; the static export renders the All season stand-in. */}
          <Suspense fallback={<LeagueLeadersPanelStatic data={leaders} />}>
            <LeagueLeadersPanel data={leaders} />
          </Suspense>

          <HowToReadDisclosure pageKey="players">
            The PRA (Points + Rebounds + Assists) <GlossaryTerm term="z-score" /> measures how far a
            player&rsquo;s projected production sits from the league average, in standard deviations.
            Use &ldquo;Show&rdquo; at the top to switch every figure between the raw value (the default),
            the raw value with its percentile among players at the same position (guards, forwards or
            centers; &ldquo;92nd&rdquo; means higher than 92% of them), and the raw value with its z-score
            within that position. In the raw view a player marked &ldquo;Outlier&rdquo; has projected points,
            rebounds, assists or their sum at least 2 standard deviations (|z| ≥ 2) from all players; in the percentile
            and z-score views it means a projected PRA at least 2 standard deviations from other players at
            his position. That is not necessarily a
            mistake in the projection, just a statistically rare value worth a second look.
          </HowToReadDisclosure>

          <PlayersClient players={players} scores={projectionScores} />

          {/* Season win probability added (front-office#343, WP-1): current season, not projections. */}
          <WpaSeasonSection data={wpa} methodology={wpaMethodology} />
        </div>
      </PlayerDetailProvider>
      </ScoreViewProvider>
    </div>
  );
}
