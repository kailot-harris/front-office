import { Metadata } from 'next';
import { getPostseasonOpsData, getRotationBullpen } from '@/lib/data';
import { RotationBullpenClient } from '@/components/rotationBullpen/RotationBullpenClient';
import { BullpenWorkloadPanel } from '@/components/rotationBullpen/BullpenWorkloadPanel';
import { HowToRead } from '@/components/HowToRead';
import { DataFreshness, payloadGeneratedAt } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';

export const metadata: Metadata = {
  title: 'Rotation & Bullpen',
  description:
    'How each MLB club used its pitching staff and lineup: starting rotation order, rest and innings per start; bullpen roles and when each reliever came in; batting orders, platoons and starts by position.',
};

export default function RotationBullpenPage() {
  const data = getRotationBullpen();
  const ops = getPostseasonOpsData();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-8">
      <div className="relative pb-6">
        <h1 className="text-3xl font-black tracking-tight text-white">
          <span className="text-sky-400">MLB</span> Rotation &amp; Bullpen
        </h1>
        <DataFreshness generatedAt={payloadGeneratedAt(data)} source={DATA_SOURCES.rotationBullpen} />
        <p className="text-slate-400 text-sm mt-1">
          {data ? `${data.season_label}. ` : ''}Who started, who closed, who came in when, and who batted where.
        </p>
        <div className="max-w-xl mt-4">
          <HowToRead pageKey="rotation-bullpen">
            Pick a club. The rotation table shows how often each starter took the ball, how deep he went and how
            many days he rested between starts. The bullpen table sorts relievers into closer, setup and middle relief
            by a fixed rule on saves and holds, then shows the inning and the score when each one came in. The lineup
            tables show the usual batting order against right- and left-handed starters and who started at each
            position; &quot;Platoon&quot; marks a position where the regular changed with the starter&apos;s hand.
          </HowToRead>
        </div>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-sky-400 via-sky-500/40 to-transparent" />
      </div>

      <RotationBullpenClient data={data} />

      <section aria-labelledby="rb-workload" className="space-y-3">
        <div>
          <h2 id="rb-workload" className="text-xl font-bold text-white">
            Bullpen workload, all clubs
          </h2>
          <DataFreshness generatedAt={payloadGeneratedAt(ops)} source={DATA_SOURCES.postseason} />
          <p className="text-sm text-slate-400 mt-1 max-w-3xl">
            The workload model&apos;s season-end reading for each club (mlb_bullpen_fatigue.R): recent pitch counts and
            back-to-back appearances. This table moved here from the Postseason page.
          </p>
        </div>
        <BullpenWorkloadPanel rows={ops.bullpen_status} />
      </section>
    </div>
  );
}
