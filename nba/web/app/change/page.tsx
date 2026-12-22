import fs from 'fs';
import path from 'path';
import { ChangeBoardClient } from '@/components/ChangeBoardClient';
import { DataFreshness } from '@/components/DataFreshness';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';
import type { ChangeBoardPayload } from '@/lib/changeBoardTypes';

function getChangeBoard(): ChangeBoardPayload | null {
  try {
    return JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'change_board.json'), 'utf8')) as ChangeBoardPayload;
  } catch (error) {
    console.error('Error reading change_board.json:', error);
    return null;
  }
}

export const metadata = {
  title: 'Change',
  description: 'NBA players whose last 9 or 18 games differ, per minute, from their own earlier games this season by more than chance explains.',
};

export default function ChangePage() {
  const data = getChangeBoard();
  return (
    <div className="mx-auto max-w-7xl space-y-6 px-4 py-8 sm:px-6 lg:px-8">
      <div>
        <h1 className="text-3xl font-black tracking-tight text-white">Change</h1>
        <DataFreshness generatedAt={payloadGeneratedAt(data)} source={DATA_SOURCES.changeBoard} className="mt-1" />
        <p className="mt-1 text-sm text-slate-400">
          Who has improved or slumped lately, compared with their own earlier games this season.
        </p>
      </div>
      <HowToReadDisclosure pageKey="change">
        Each player is compared with their own earlier games this season, per minute. Minutes per game are shown beside each
        rate: a big change in minutes can still put a player on the list. Players whose change is larger than chance usually
        explains. Some may still be luck, more often on 9-game lists and for threes and blocks. The start date is an
        estimate. Each season the board opens after {data?.rules.min_league_games ?? 150} league games. It describes games
        already played, not what comes next.
      </HowToReadDisclosure>
      <ChangeBoardClient data={data} />
    </div>
  );
}
