/**
 * TEST-ONLY page: the shared standard-score UI (front-office#382, ZS-2.1) in each of its
 * states, for tests/e2e/standard-scores.spec.ts (axe plus keyboard checks).
 *
 * Never part of the published site. Two gates:
 * 1. The `.e2e.tsx` extension. next.config.mjs adds `e2e.tsx` to pageExtensions only when
 *    WNBA_E2E_FIXTURES=1, so a normal `next build` (the deploy build and the suite's
 *    production build) does not see this file as a page at all: no route, no HTML in out/.
 *    Only tests/e2e/fixture-server.mjs, started by playwright.config.ts, builds with it.
 * 2. Should the extension gate ever be widened by accident, the page still renders the
 *    not-found page unless the flag is set.
 * It is not linked from any nav, and it asks search engines not to index it.
 *
 * Data: tests/e2e/standard-scores.fixture.json, a made-up row, not real figures.
 */
import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { OutlierMarker } from '@/components/fo-shared/OutlierMarker';
import { PercentileCell } from '@/components/fo-shared/PercentileCell';
import { StandardScoreTooltip } from '@/components/fo-shared/StandardScoreTooltip';
import {
  percentileHeaderLabel,
  readStandardScore,
  type StandardScoresBlock,
} from '@/components/fo-shared/standardScores';
import fixture from '../../../tests/e2e/standard-scores.fixture.json';

export const metadata: Metadata = {
  title: 'Standard-score fixture (test only)',
  robots: { index: false, follow: false },
};

const block = fixture.standard_scores as StandardScoresBlock;
const row = fixture.row as Record<string, unknown>;

export default function StandardScoresFixturePage() {
  if (process.env.WNBA_E2E_FIXTURES !== '1') notFound();

  const pts = readStandardScore(row, block, 'pts', { unit: 'points per game', peerLabel: 'WNBA players', sample: fixture.row.minutes });
  const ptsGuards = readStandardScore(row, block, 'pts', {
    unit: 'points per game',
    position: 'G',
    peerLabel: 'guards',
    sample: fixture.row.minutes,
  });
  const tov = readStandardScore(row, block, 'tov', { unit: 'turnovers per game', peerLabel: 'WNBA players', sample: fixture.row.minutes });
  const ast = readStandardScore(row, block, 'ast', { unit: 'assists per game', peerLabel: 'WNBA players', sample: fixture.row.minutes });
  const fg3 = readStandardScore(row, block, 'fg3_pct', { unit: 'three-point percentage', digits: 3, peerLabel: 'WNBA players', sample: fixture.row.fg3a });
  const blk = readStandardScore(row, block, 'blk', { unit: 'blocks per game', peerLabel: 'WNBA players' });
  const rapm = readStandardScore(row, block, 'rapm', { unit: 'points per 100 possessions', peerLabel: 'WNBA players' });
  const proj = readStandardScore(row, block, 'proj_pts', { unit: 'points per game', peerLabel: 'WNBA players' });

  const cells = [
    { id: 'ranked-up', label: 'Points (ranked, outlier above)', data: pts, compact: false },
    { id: 'ranked-position', label: 'Points among guards (position headline)', data: ptsGuards, compact: false },
    { id: 'ranked-down', label: 'Turnovers (ranked, outlier below, lower is better)', data: tov, compact: false },
    { id: 'compact', label: 'Assists (ranked, compact marker)', data: ast, compact: true },
    { id: 'early-read', label: 'Three-point percentage (early read)', data: fg3, compact: false },
    { id: 'hidden', label: 'Blocks (hidden: value only)', data: blk, compact: false },
    { id: 'pending', label: 'RAPM (pending: value only)', data: rapm, compact: false },
    { id: 'projected', label: 'Projected points (projection)', data: proj, compact: false },
  ];

  return (
    <main className="p-6" data-testid="standard-scores-fixture">
      <h1 className="text-xl font-semibold">Standard-score fixture (test only)</h1>
      <p className="mt-2 text-sm">Made-up figures for automated accessibility checks.</p>
      <table className="mt-4" data-testid="fixture-table">
        <caption className="sr-only">Standard-score states</caption>
        <thead>
          <tr>
            <th scope="col" className="pr-6 text-left">State</th>
            <th scope="col" className="text-left">{percentileHeaderLabel('WNBA players', block.season)}</th>
          </tr>
        </thead>
        <tbody>
          {cells.map((c) => (
            <tr key={c.id}>
              <th scope="row" className="pr-6 py-2 text-left font-normal">{c.label}</th>
              <td className="py-2">
                <PercentileCell {...c.data} compactMarker={c.compact} testId={`cell-${c.id}`} />
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      <section className="mt-6" aria-label="Standalone parts">
        <h2 className="text-lg font-semibold">Standalone parts</h2>
        <p className="mt-2" data-testid="standalone-marker">
          Marker on its own: <OutlierMarker z={-2.6} peerLabel="centers" outlierAbsZ={block.outlier_abs_z} />
        </p>
        <p className="mt-2" data-testid="standalone-tooltip">
          Default trigger: <StandardScoreTooltip {...pts} testId="standalone" />
        </p>
      </section>
    </main>
  );
}
