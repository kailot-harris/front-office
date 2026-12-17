/**
 * TEST-ONLY fixture page for tests/e2e/live-cards.spec.ts: the real Matchups page body
 * (components/matchups/MatchupsView) rendered from a recorded slate,
 * tests/fixtures/mlb-matchups-week32-20261030.json, in which World Series game 849801 is still
 * Scheduled. The spec then no longer depends on the published data keeping a game unplayed.
 *
 * Never on the published site, by the same two gates as app/e2e-fixtures/standard-scores:
 * the `.e2e.tsx` extension is compiled only when FO_E2E_FIXTURES=1 (the Playwright fixture
 * server), and the page calls notFound() without it. Not linked from any nav, hub or sitemap.
 */
import { notFound } from 'next/navigation';
import { MatchupsView } from '@/components/matchups/MatchupsView';
import type { Matchup, MatchupsIndex } from '@/lib/matchupTypes';
import fixture from '@/tests/fixtures/mlb-matchups-week32-20261030.json';

export const metadata = {
  title: 'Live cards fixture: Matchups',
  robots: { index: false, follow: false },
};

export default function LiveCardsMatchupsFixturePage() {
  if (process.env.FO_E2E_FIXTURES !== '1') notFound();
  const index = fixture.index as unknown as MatchupsIndex;
  const week = fixture.week as unknown as Matchup[];
  return (
    <MatchupsView
      dataset={index}
      initialMatchups={week}
      weekGames={{ [index.active_week]: week.map((m) => m.game_pk) }}
    />
  );
}
