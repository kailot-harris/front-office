import fs from 'fs';
import path from 'path';
import { TrackRecordTab } from '@/components/fo-shared/TrackRecord';
import type { ForecastLedger } from '@/components/fo-shared/ledgerStats';

export const metadata = {
  title: 'Track record',
  description:
    'How the NFL model did on win probabilities published before each game: games graded, accuracy, skill against simple baselines, and calibration.',
};

/** web/public/data/forecast_ledger.json, read at build time; null when not published. */
function readLedger(): ForecastLedger | null {
  const file = path.join(process.cwd(), 'public', 'data', 'forecast_ledger.json');
  if (!fs.existsSync(file)) return null;
  return JSON.parse(fs.readFileSync(file, 'utf-8')) as ForecastLedger;
}

// The ledger's forecasts are the Matchups page's pre-game win probabilities, so the
// methodology link goes to that model's section (NFL's Diagnostics methodology page
// covers only the evaluation cadence).
export default function TrackRecordPage() {
  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8">
      <TrackRecordTab ledger={readLedger()} sportLabel="NFL" methodologyHref="/matchups/methodology#models" />
    </div>
  );
}
