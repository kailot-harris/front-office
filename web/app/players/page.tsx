import { getClutchData, getPlayerLeaders, getPlayerWpa, getQbProfiles, getQbProfileScores } from '@/lib/data';
import { topTenOnly } from '@/lib/playerLeadersTypes';
import { attachQbIds } from '@/components/playerDetail/playerIds';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import { LeagueLeadersPanel } from '@/components/LeagueLeadersPanel';
import PlayersClient from '@/components/PlayersClient';
import { WpaSeasonSection } from '@/components/wpa/WpaSeasonSection';
import { ScoreViewProvider } from '@/components/fo-shared/ScoreViewContext';
import { ScoreViewSwitcher } from '@/components/fo-shared/ScoreViewSwitcher';
import { generatedAtOf } from '@/lib/dataStamp';

export const metadata = {
  title: 'Quarterback & Player Analytics',
  description: 'Rolling per-dropback EPA and CPOE tracking, backup QB projected margin impact, and player efficiency tiers.',
};

export default function PlayersPage() {
  const qbs = getQbProfiles();
  // player_qb_profiles.json has no id: attach the GSIS id from the clutch payload (front-office#285).
  const qbsWithIds = attachQbIds(qbs, getClutchData());
  const leaders = getPlayerLeaders();
  const wpa = getPlayerWpa();
  // Percentile and z-score rules for the QB table (front-office#386).
  const qbScores = getQbProfileScores();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8">
      {/* Raw / Percentile / z-score view for the leaders, the QB table and the panel
          (front-office#386). Live now; there is no launch date. */}
      <ScoreViewProvider>
        {/* One player panel for the page: leader and table names open it in place. */}
        <PlayerDetailProvider>
          <ScoreViewSwitcher className="mb-4" />
          <LeagueLeadersPanel data={leaders && topTenOnly(leaders)} />
          <PlayersClient initialQbs={qbsWithIds} dataGeneratedAt={generatedAtOf(qbs, leaders)} qbScores={qbScores} />
          <WpaSeasonSection data={wpa} />
        </PlayerDetailProvider>
      </ScoreViewProvider>
    </div>
  );
}
