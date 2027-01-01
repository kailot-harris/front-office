import { Metadata } from 'next';
import fs from 'fs';
import path from 'path';
import { getPlayersData } from '@/lib/data';
import { PlayersClient } from '@/components/PlayersClient';
import { HowToRead } from '@/components/HowToRead';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { GlossaryTerm } from '@/components/Glossary';
import { LeagueLeadersPanel } from '@/components/LeagueLeadersPanel';
import { topTenOnly, type PlayerLeadersPayload } from '@/lib/playerLeadersTypes';
import { DataFreshness, payloadGeneratedAt } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import { ScoreViewProvider } from '@/components/fo-shared/ScoreViewContext';
import { ScoreViewSwitcher } from '@/components/fo-shared/ScoreViewSwitcher';

function getPlayerLeaders(): PlayerLeadersPayload | null {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'player_leaders.json');
    return JSON.parse(fs.readFileSync(filePath, 'utf-8')) as PlayerLeadersPayload;
  } catch (error) {
    console.error('Error reading player_leaders.json:', error);
    return null;
  }
}

export const metadata: Metadata = {
  title: 'Batter & Pitcher Projections',
  description:
    '630 batters and 649 pitchers with Hierarchical Empirical Bayes pooled rates, Marcel counting projections, and spatial spray/strike-zone maps.',
};

// Only the first screen's worth of rows is serialized into the generated HTML
// (issue #134 — inlining the full ~1,279-player dataset ballooned the route to
// 1.6+ MB of HTML). PlayersClient fetches the full dataset client-side from
// /data/projections_season_players.json once the page is interactive.
const INITIAL_PLAYER_ROWS = 60;

export default function PlayersPage() {
  const players = getPlayersData().slice(0, INITIAL_PLAYER_ROWS);
  const leaders = getPlayerLeaders();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div className="relative pb-6">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <h1 className="text-3xl font-black tracking-tight text-white flex items-center gap-3">
              <span><span className="text-sky-400">MLB</span> Batter & Pitcher Projections</span>
            </h1>
            <DataFreshness generatedAt={payloadGeneratedAt(leaders)} source={DATA_SOURCES.players} />
            <p className="text-slate-400 text-sm mt-1">
              Players: batters and pitchers, with adjusted rates, projections and spray charts.{' '}
              <MethodologyLink href="/methodology/#players" />
            </p>
            <div className="max-w-xl mt-4">
              <HowToRead pageKey="players">
                &quot;Raw&quot; columns are a player&apos;s unadjusted season rates — <GlossaryTerm term="wOBA" /> for
                batters, <GlossaryTerm term="xFIP" /> for pitchers. &quot;Pooled&quot; columns apply{' '}
                <GlossaryTerm term="Empirical Bayes" /> shrinkage toward the league average, which
                pulls small-sample players closer to a typical rate and matters most for anyone
                with limited playing time. Select a player to open their panel: projection, play style profile, clutch
                profile and spray chart or strike-zone map.
              </HowToRead>
            </div>
          </div>
        </div>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-sky-400 via-sky-500/40 to-transparent" />
      </div>

      {/* Raw / Percentile / z-score (front-office#385): one view for the leader cards,
          the table and the player panel; raw is the default and renders as before. */}
      <ScoreViewProvider>
        <ScoreViewSwitcher />
        <PlayerDetailProvider>
          <LeagueLeadersPanel data={leaders && topTenOnly(leaders)} />

          <PlayersClient players={players} />
        </PlayerDetailProvider>
      </ScoreViewProvider>
    </div>
  );
}
