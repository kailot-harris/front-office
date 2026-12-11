import { getClutchData, getPlayerLeaders, getPlayerWpa, getQbProfiles } from '@/lib/data';
import { attachQbIds } from '@/components/playerDetail/playerIds';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import { LeagueLeadersPanel } from '@/components/LeagueLeadersPanel';
import PlayersClient from '@/components/PlayersClient';
import { WpaSeasonSection } from '@/components/wpa/WpaSeasonSection';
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

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8">
      {/* One player panel for the page: leader and table names open it in place. */}
      <PlayerDetailProvider>
        <LeagueLeadersPanel data={leaders} />
        <PlayersClient initialQbs={qbsWithIds} dataGeneratedAt={generatedAtOf(qbs, leaders)} />
        <WpaSeasonSection data={wpa} />
      </PlayerDetailProvider>
    </div>
  );
}
