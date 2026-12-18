/**
 * TEST-ONLY fixture page for the shared standard-score UI (front-office#382, ZS-2.1):
 * PercentileCell, StandardScoreTooltip and OutlierMarker in each state, rendered from
 * tests/e2e/standard-scores.fixture.json for tests/e2e/standard-scores.spec.ts.
 *
 * Never on the published site. Two gates:
 * 1. The `.e2e.tsx` extension. next.config.mjs adds 'e2e.tsx' to pageExtensions only when
 *    FO_E2E_FIXTURES=1, which only the Playwright fixture server (playwright.config.ts,
 *    `next dev`) sets. Any other build does not compile this file, so the static export in
 *    out/ has no route for it, and tests/unit/e2e-route-scope.test.ts (page.tsx files only)
 *    does not list it.
 * 2. If it is ever compiled without the variable, it calls notFound().
 * Not linked from any nav, hub or sitemap.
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
  title: 'Standard-score UI fixture',
  robots: { index: false, follow: false },
};

const block = fixture.standard_scores as StandardScoresBlock;
const row = fixture.row as Record<string, unknown>;

export default function StandardScoresFixturePage() {
  if (process.env.FO_E2E_FIXTURES !== '1') notFound();

  const guard = { position: 'G', peerLabel: 'guards' };
  const cases = [
    {
      id: 'ranked-up',
      label: 'Ranked, outlier above',
      data: readStandardScore(row, block, 'rimDeterrenceIndex', { ...guard, unit: 'rim deterrence index', sample: row.minutes as number }),
    },
    {
      id: 'ranked-down',
      label: 'Ranked, outlier below (lower is better)',
      data: readStandardScore(row, block, 'rimDfgDelta', { ...guard, unit: 'points of rim FG%', sample: row.minutes as number }),
    },
    {
      id: 'compact',
      label: 'Ranked, compact marker',
      compact: true,
      data: readStandardScore(row, block, 'rimDeterrenceIndex', { ...guard, unit: 'rim deterrence index', sample: row.minutes as number }),
    },
    {
      id: 'early-read',
      label: 'Early read',
      data: readStandardScore(row, block, 'clutchTsPct', { peerLabel: 'NBA players', digits: 3, sample: row.clutchShotAttempts as number }),
    },
    {
      id: 'hidden',
      label: 'Hidden (value only)',
      data: readStandardScore(row, block, 'dRapm', guard),
    },
    {
      id: 'pending',
      label: 'Pending (value only)',
      data: readStandardScore(row, block, 'poaNavigation', guard),
    },
    {
      id: 'projected',
      label: 'Projected',
      data: readStandardScore(row, block, 'projPts', { peerLabel: 'NBA players', unit: 'points per game' }),
    },
  ];

  return (
    <div className="max-w-4xl mx-auto px-4 py-8 space-y-6" data-testid="ss-fixture">
      <h1 className="text-2xl font-bold" tabIndex={-1} data-testid="ss-fixture-start">
        Standard-score UI fixture
      </h1>
      <table className="text-sm">
        <caption className="text-left pb-2">Percentile cells in each state</caption>
        <thead>
          <tr>
            <th scope="col" className="text-left pr-6">State</th>
            <th scope="col" className="text-left">{percentileHeaderLabel('guards', block.season)}</th>
          </tr>
        </thead>
        <tbody>
          {cases.map((c) => (
            <tr key={c.id}>
              {/* Row padding keeps each 21px-tall cell button clear of its neighbours (WCAG 2.5.8 spacing). */}
              <th scope="row" className="text-left pr-6 py-2 font-normal">{c.label}</th>
              <td className="py-2">
                <PercentileCell {...c.data} compactMarker={c.compact ?? false} testId={`cell-${c.id}`} />
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      <section aria-labelledby="ss-fixture-standalone">
        <h2 id="ss-fixture-standalone" className="text-lg font-semibold">Standalone</h2>
        <div data-testid="standalone-marker">
          <OutlierMarker z={-2.4} peerLabel="centers" />
        </div>
        {/* A div, not a p: the tooltip is a <ul>, which a <p> cannot hold (hydration error). */}
        <div>
          Default trigger{' '}
          <StandardScoreTooltip {...cases[0].data} testId="standalone-tip" />
        </div>
        <div
          className="overflow-hidden border rounded p-2 flex items-center justify-between"
          data-testid="edge-row"
        >
          <StandardScoreTooltip {...cases[0].data} testId="edge-left" />
          <span>Row label</span>
          <StandardScoreTooltip {...cases[0].data} testId="edge-right" />
        </div>
      </section>
    </div>
  );
}
