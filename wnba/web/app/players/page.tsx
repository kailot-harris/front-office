import { Metadata } from 'next';
import fs from 'fs';
import path from 'path';
import { getPlayersData, getPayloadGeneratedAt } from '@/lib/data';
import { PlayersClient } from '@/components/PlayersClient';
import { HowToRead } from '@/components/HowToRead';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { LeagueLeadersPanel } from '@/components/LeagueLeadersPanel';
import { topTenOnly, type PlayerLeadersPayload } from '@/lib/playerLeadersTypes';
import { DataStamp } from '@/components/DataStamp';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import { ScoreViewProvider } from '@/components/fo-shared/ScoreViewContext';
import { ScoreViewSwitcher } from '@/components/fo-shared/ScoreViewSwitcher';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';

// League leaders panel (WNBA_analytics#268): read at build time; a missing or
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

// ZS-1 percentile block for the projections (front-office#384); missing file: value only.
function getProjectionScores(): StandardScoresBlock | null {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'projections_season_players.standard_scores.json');
    return (JSON.parse(fs.readFileSync(filePath, 'utf-8')) as { standard_scores?: StandardScoresBlock }).standard_scores ?? null;
  } catch (error) {
    console.error('Error reading projections_season_players.standard_scores.json:', error);
    return null;
  }
}

export const metadata: Metadata = {
  title: 'Player Ratings & Projections',
  description:
    'Season-long per-game and total projections for every active WNBA roster player, with statistical outlier flags and uncertainty bands.',
};

export default function PlayersPage() {
  const players = getPlayersData();
  const leaders = getPlayerLeaders();
  const projectionScores = getProjectionScores();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div className="relative pb-6">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <h1 className="text-3xl font-black tracking-tight text-white flex items-center gap-3">
              <span>
                <span className="text-accent-400">WNBA</span> Player Ratings & Projections
              </span>
            </h1>
            <DataStamp generatedAt={getPayloadGeneratedAt('player_leaders.json')} source="ESPN box scores via wehoop (SportsDataverse, CC BY 4.0)" />
            <p className="text-slate-400 text-sm mt-1">
              Players: projected games, minutes, points, rebounds and assists.{' '}
              <MethodologyLink href="/methodology/#players" />
            </p>
            <div className="mt-2">
              <HowToRead pageKey="players">
                Switch between per-game and season-total views with the toggle above the table;
                every column re-sorts on click. A player flagged &quot;Outlier&quot; has a
                projected stat more than 2 standard deviations (|z| &gt; 2.0) from the position
                average — a signal the projection is unusually extreme, not necessarily wrong, so
                worth a second look rather than an automatic discount.
              </HowToRead>
            </div>
          </div>
        </div>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-violet-400 via-violet-500/40 to-transparent" />
      </div>

      {/* One Raw / Percentile / z-score view for the leaders, the table and the player panel
          (front-office#384); the switcher sits once, at the top of the hub content. Raw is the
          default and renders the page as before. There is no launch date (owner, 2026-12-11). */}
      <ScoreViewProvider>
      {/* One player panel for the page (front-office#285): every name below opens it. */}
      <PlayerDetailProvider>
        <div className="space-y-6">
          <ScoreViewSwitcher />

          <LeagueLeadersPanel
            data={leaders && topTenOnly(leaders)}
            roster={players.map((p) => ({ player_id: p.player_id, player_name: p.player_name, team: p.team }))}
          />

          <PlayersClient players={players} scores={projectionScores} />
        </div>
      </PlayerDetailProvider>
      </ScoreViewProvider>
    </div>
  );
}
