/**
 * TEST-ONLY page: the shared percentile cell, tooltip and outlier marker (front-office#382)
 * rendered from tests/e2e/standard-scores.fixture.json, for tests/e2e/standard-scores-axe.spec.ts.
 * URL in the e2e build: /e2e-fixtures/standard-scores/. Never link to it.
 *
 * Gate (keeps it off the published site):
 * 1. The file is named page.e2e.tsx. next.config.mjs adds 'e2e.tsx' to pageExtensions only when
 *    FO_E2E_FIXTURES=1, so every other build, including the front-office deploy's plain
 *    `npm run build`, does not see a page here and the static export has no file for it.
 *    scripts/run-test-suite.mjs sets FO_E2E_FIXTURES=1 for its build stage, the export the
 *    e2e stage serves.
 * 2. The page calls notFound() unless FO_E2E_FIXTURES=1, in case the extension gate is ever
 *    widened by mistake.
 * Because the file is not named page.tsx, tests/helpers/app-routes.ts does not list it, so no
 * route sweep, sidebar check or nav picks it up.
 */
import { notFound } from 'next/navigation';
import { OutlierMarker } from '@/components/fo-shared/OutlierMarker';
import { PercentileCell } from '@/components/fo-shared/PercentileCell';
import { StandardScoreTooltip } from '@/components/fo-shared/StandardScoreTooltip';
import {
  percentileHeaderLabel,
  readStandardScore,
  type StandardScoresBlock,
} from '@/components/fo-shared/standardScores';
import fixture from '@/tests/e2e/standard-scores.fixture.json';

export const metadata = {
  title: 'Test fixture',
  robots: { index: false, follow: false },
};

const block = fixture.standard_scores as StandardScoresBlock;
const row = fixture.row as Record<string, unknown>;
const qb = { position: 'QB', peerLabel: 'quarterbacks' };

export default function StandardScoresFixturePage() {
  if (process.env.FO_E2E_FIXTURES !== '1') notFound();

  const rows = [
    {
      id: 'ranked-up',
      label: 'EPA per play (outlier above)',
      data: readStandardScore(row, block, 'epa_per_play', { ...qb, unit: 'EPA per play', digits: 2, sample: row.dropbacks as number }),
    },
    {
      id: 'ranked-down',
      label: 'Sack rate (outlier below, lower is better)',
      data: readStandardScore(row, block, 'sack_rate', { ...qb, unit: '% of dropbacks', digits: 1, sample: row.dropbacks as number }),
    },
    {
      id: 'compact',
      label: 'Air yards per attempt (compact marker)',
      data: readStandardScore(row, block, 'air_yards_per_attempt', { ...qb, unit: 'air yards per attempt', digits: 1, sample: row.attempts as number }),
      compact: true,
    },
    {
      id: 'early-read',
      label: 'Completion % over expected (early read)',
      data: readStandardScore(row, block, 'cpoe', { ...qb, unit: 'percentage points', digits: 1, sample: row.early_dropbacks as number }),
    },
    {
      id: 'hidden',
      label: 'Turnover-worthy play rate (hidden)',
      data: readStandardScore(row, block, 'turnover_worthy_rate', { ...qb, unit: '% of dropbacks', digits: 1 }),
    },
    {
      id: 'pending',
      label: 'Pressure-to-sack rate (pending)',
      data: readStandardScore(row, block, 'pressure_to_sack', { ...qb, unit: '% of pressures', digits: 1 }),
    },
    {
      id: 'projected',
      label: 'Projected passing yards (projection)',
      data: readStandardScore(row, block, 'proj_pass_yards', { ...qb, unit: 'passing yards', digits: 0 }),
    },
  ];

  return (
    <div className="max-w-4xl mx-auto px-4 sm:px-6 lg:px-8 py-8">
      <h1 className="text-xl font-bold">Standard score components (test fixture)</h1>
      <p className="mt-2 text-sm">Fixture data for end-to-end tests only. {String(row.player)}.</p>

      <table className="mt-6 text-sm" data-testid="ss-fixture-table">
        <caption className="text-left">Fixture quarterback, {block.season}</caption>
        <thead>
          <tr>
            <th scope="col" className="text-left pr-6">Stat</th>
            <th scope="col" className="text-left">{percentileHeaderLabel('quarterbacks', block.season)}</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.id} data-testid={`ss-row-${r.id}`}>
              <th scope="row" className="text-left font-normal pr-6 py-1">{r.label}</th>
              <td className="py-1">
                <PercentileCell {...r.data} compactMarker={r.compact ?? false} testId={`ss-${r.id}`} />
              </td>
            </tr>
          ))}
        </tbody>
      </table>

      <h2 className="mt-8 text-lg font-bold">Standalone pieces</h2>
      <p className="mt-2 text-sm" data-testid="ss-standalone-tooltip">
        EPA per play {' '}
        <StandardScoreTooltip {...rows[0].data} testId="ss-standalone" />
      </p>
      <p className="mt-2 text-sm" data-testid="ss-standalone-markers">
        <OutlierMarker z={2.31} peerLabel="quarterbacks" outlierAbsZ={2} />{' '}
        <OutlierMarker z={-2.12} peerLabel="quarterbacks" outlierAbsZ={2} compact />
      </p>
    </div>
  );
}
