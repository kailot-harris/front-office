import { getDiagnostics } from '@/lib/data';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';
import { DiagnosticsClient } from '@/components/DiagnosticsClient';
import { SeasonSourceBadge } from '@/components/SeasonSourceBadge';
import { SEASON_SOURCES } from '@/lib/season';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import fs from 'fs';
import path from 'path';
import { summarizeKind, type ForecastLedger } from '@/components/fo-shared/ledgerStats';

/** Genuine-row figures from web/public/data/forecast_ledger.json (the Track record source), or null. */
function readTrackRecord() {
  const file = path.join(process.cwd(), 'public', 'data', 'forecast_ledger.json');
  if (!fs.existsSync(file)) return null;
  const s = summarizeKind(JSON.parse(fs.readFileSync(file, 'utf-8')) as ForecastLedger, 'genuine');
  return { baselineHomeRecordAccuracy: s.baselineHomeRecordAccuracy, skillVsHomeRecord: s.skillVsHomeRecord };
}

export const metadata = {
  title: 'Modeling Diagnostics & Calibration',
  description:
    "The NBA model's pre-game forecasts broken down: calibration by probability band, accuracy by confidence, team and month, forecast errors, and a two-season historical backtest.",
};

export default function DiagnosticsPage() {
  const diagnostics = getDiagnostics();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div className="relative pb-6">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <h1 className="text-3xl font-black tracking-tight text-white flex items-center gap-3">
              <span><span className="text-orange-400">NBA</span> Modeling Diagnostics</span>
              <SeasonSourceBadge
                season={SEASON_SOURCES.diagnostics.season}
                kind={SEASON_SOURCES.diagnostics.kind}
                label="Graded season"
                title={SEASON_SOURCES.diagnostics.note}
              />
            </h1>
            <DataFreshness generatedAt={payloadGeneratedAt(diagnostics)} source={DATA_SOURCES.diagnostics} className="mt-1" />
            <p className="text-slate-400 text-sm mt-1">
              This season&apos;s pre-game forecasts broken down by probability band, confidence, team and month, with the
              backtest on the two previous seasons at the foot of the page.
            </p>
          </div>
        </div>
        <div className="w-full h-[2px] bg-gradient-to-r from-orange-400 via-orange-500/40 to-transparent mt-4" />
      </div>

      <HowToReadDisclosure pageKey="diagnostics">
        Lower <GlossaryTerm term="Brier score" /> is better calibration (0 is a perfect forecast,
        0.25 is a coin-flip baseline). The reliability curve compares predicted win probabilities
        against how often those predictions actually came true — points on the diagonal are
        well-calibrated.
      </HowToReadDisclosure>

      <DiagnosticsClient diagnostics={diagnostics} trackRecord={readTrackRecord()} />
    </div>
  );
}
