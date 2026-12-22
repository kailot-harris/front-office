import fs from 'fs';
import path from 'path';
import { DataFreshness } from '@/components/DataFreshness';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { HotPlayersClient } from '@/components/HotPlayersClient';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';
import type { HotPlayersPayload } from '@/lib/hotPlayersTypes';

function getHotPlayers(): HotPlayersPayload | null {
  try {
    return JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'hot_players.json'), 'utf8')) as HotPlayersPayload;
  } catch (error) {
    console.error('Error reading hot_players.json:', error);
    return null;
  }
}

export const metadata = {
  title: 'Hot Players',
  description: 'NBA players ranked by their last 5, 9 or 18 games compared with the league, beside their usual level this season.',
};

export default function HotPlayersPage() {
  const data = getHotPlayers();
  return (
    <div className="mx-auto max-w-7xl space-y-6 px-4 py-8 sm:px-6 lg:px-8">
      <div>
        <h1 className="text-3xl font-black tracking-tight text-white">Hot Players</h1>
        <DataFreshness generatedAt={payloadGeneratedAt(data)} source={DATA_SOURCES.hotPlayers} className="mt-1" />
        <p className="mt-1 text-sm text-slate-400">
          Who has been furthest above the league lately, beside their usual level this season.
        </p>
      </div>
      <HowToReadDisclosure pageKey="hot-players">
        The <GlossaryTerm term="z-score" /> says how far a player&rsquo;s recent average sits from the league&rsquo;s: 0 is
        average, and +2 or more is rare and gets a marker. &ldquo;Usual&rdquo; puts their earlier games this season on the same
        scale, so a star reads high in both columns. Usual needs{' '}
        {data?.rules.usual_min_games ?? 10} earlier games and stays blank until then. Filters hide rows; every score still
        compares a player with the whole league. Each season the board opens after{' '}
        {data?.rules.min_league_games ?? 150} league games. It describes games already played, not what comes next.
      </HowToReadDisclosure>
      <HotPlayersClient data={data} />
    </div>
  );
}
