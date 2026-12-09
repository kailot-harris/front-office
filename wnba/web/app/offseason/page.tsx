import { Metadata } from 'next';
import { getOffseasonMonitorData, getPayloadGeneratedAt, getPlayersData } from '@/lib/data';
import { OffseasonMonitorClient } from '@/components/OffseasonMonitorClient';
import { DataStamp } from '@/components/DataStamp';

export const metadata: Metadata = {
  title: 'Offseason Moves: 2026-27 Monitor',
  description:
    'Weekly state-diff intelligence engine tracking confirmed transactions, reported rumors, CBA hard cap metrics, and 2027 model baseline priors.',
};

export default function OffseasonMonitorPage() {
  const dataset = getOffseasonMonitorData();
  // Roster names link to the player panel on /players (front-office#285).
  const rosterPlayers = getPlayersData().map((p) => ({ player_id: p.player_id, player_name: p.player_name }));

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <OffseasonMonitorClient
        initialDataset={dataset}
        rosterPlayers={rosterPlayers}
        dataStamp={<DataStamp generatedAt={getPayloadGeneratedAt('offseason_monitor.json')} source="WNBA.com, ESPN and Unrivaled transaction pages" />}
      />
    </div>
  );
}
