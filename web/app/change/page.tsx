import fs from 'fs';
import path from 'path';
import { ChangeBoardClient } from '@/components/ChangeBoardClient';
import { DataFreshness } from '@/components/DataFreshness';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';
import { joinWindows, type ChangeBoardPayload } from '@/lib/changeBoardTypes';

function getChangeBoard(): ChangeBoardPayload | null {
  try {
    return JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'change_board.json'), 'utf8')) as ChangeBoardPayload;
  } catch (error) {
    console.error('Error reading change_board.json:', error);
    return null;
  }
}

const windowsText = (data: ChangeBoardPayload | null) => (data?.rules?.windows?.length ? joinWindows(data.rules.windows) : null);

export function generateMetadata() {
  const windows = windowsText(getChangeBoard());
  return {
    title: 'Change',
    description: windows
      ? `NBA players whose last ${windows} games differ from their own earlier games this season by more than chance explains.`
      : 'NBA players whose recent games differ from their own earlier games this season by more than chance explains.',
  };
}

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
        Each player is compared with their own earlier games this season, in one stat at a time: a rate per 36 minutes, or a
        percentage for usage rate. Changes in percentage points (pp): a rise from 25% to 28% is +3 pp. {windowsText(data) ? `The recent stretch is the last ${windowsText(data)} games, and each stat ` : 'Each stat '}
        is offered only for the stretches where the board held up in past seasons. Minutes per game are shown beside each
        rate: a big change in minutes can still put a player on the list. A player is listed only when the change is larger
        than chance usually explains. Some listed players may still be there by luck: in past seasons, with nothing
        changing, each view shown here listed well under one player a night by chance. Views marked &ldquo;early read&rdquo; held up only
        just in past seasons: their values are greyed and marked, with their past-season counts, and their changes are likely, not
        proven. Usage rate is neither better nor worse up or down, so its lists are Up and Down. The page opens on all
        stats over the last 18 games, or over another stretch when nobody is listed there. Pick a stat to see it alone. The start date is an estimate. Each
        season the board opens after {data?.rules.min_league_games ?? 150} league games. It describes games already played,
        not what comes next.
      </HowToReadDisclosure>
      <ChangeBoardClient data={data} />
    </div>
  );
}
