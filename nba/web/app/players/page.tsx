import { getPlayersData } from '@/lib/data';
import { PlayersClient } from '@/components/PlayersClient';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';
import { SeasonSourceBadge } from '@/components/SeasonSourceBadge';
import { SEASON_SOURCES } from '@/lib/season';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { LeagueLeadersPanel } from '@/components/LeagueLeadersPanel';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import type { PlayerLeadersPayload } from '@/lib/playerLeadersTypes';
import { WpaSeasonSection } from '@/components/wpa/WpaSeasonSection';
import type { PlayerWpaFile, WpaMethodology } from '@/lib/wpaTypes';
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

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div className="relative pb-6">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <h1 className="text-3xl font-black tracking-tight text-white flex items-center gap-3">
              <span><span className="text-orange-400">NBA</span> Player Ratings & Projections</span>
              <span className="text-sm font-semibold px-2.5 py-0.5 rounded-full bg-rose-500/10 text-rose-400 border border-rose-500/20">
                330 Active Rotation Players
              </span>
              <SeasonSourceBadge
                season={SEASON_SOURCES.playerProjections.season}
                kind="projection"
                label="Projected season"
                title={SEASON_SOURCES.playerProjections.note}
              />
            </h1>
            <DataFreshness generatedAt={payloadGeneratedAt(leaders)} source={DATA_SOURCES.players} className="mt-1" />
            <p className="text-slate-400 text-sm mt-1">
              Projected 2026-2027 Games, MPG, Points, Rebounds, Assists, and Statistical Outlier Badges (|z| &gt; 2.0).
            </p>
          </div>
        </div>
        <div className="w-full h-[2px] bg-gradient-to-r from-orange-400 via-orange-500/40 to-transparent mt-4" />
      </div>

      {/* One player panel for the leaders and the table (?player=<id>, front-office#285). */}
      <PlayerDetailProvider>
        <div className="space-y-6">
          <LeagueLeadersPanel data={leaders} />

          <HowToReadDisclosure pageKey="players">
            The PRA (Points + Rebounds + Assists) <GlossaryTerm term="z-score" /> measures how far a
            player&rsquo;s projected production sits from the league average, in standard deviations.
            A player flagged as an outlier (|z| &gt; 2.0) is projected unusually far above or below
            typical production for their role — not necessarily a mistake in the projection, just a
            statistically rare value worth a second look.
          </HowToReadDisclosure>

          <PlayersClient players={players} />

          {/* Season win probability added (front-office#343, WP-1): current season, not projections. */}
          <WpaSeasonSection data={wpa} methodology={wpaMethodology} />
        </div>
      </PlayerDetailProvider>
    </div>
  );
}
