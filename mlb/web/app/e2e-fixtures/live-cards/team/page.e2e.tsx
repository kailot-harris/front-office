/**
 * TEST-ONLY fixture page for tests/e2e/live-cards.spec.ts: the real team-page schedule section
 * (components/teamPage/TeamScheduleSection) for Milwaukee, built with the real
 * buildTeamSchedule() from the recorded slate in tests/fixtures/mlb-matchups-week32-20261030.json.
 *
 * Never on the published site: same two gates as app/e2e-fixtures/live-cards/matchups.
 */
import { notFound } from 'next/navigation';
import { ScheduleSection } from '@/components/teamPage/TeamScheduleSection';
import { buildTeamSchedule } from '@/lib/teamPageData';
import type { Matchup, MatchupsIndex } from '@/lib/matchupTypes';
import fixture from '@/tests/fixtures/mlb-matchups-week32-20261030.json';

export const metadata = {
  title: 'Live cards fixture: team schedule',
  robots: { index: false, follow: false },
};

const TEAM = 'MIL';

export default function LiveCardsTeamFixturePage() {
  if (process.env.FO_E2E_FIXTURES !== '1') notFound();
  const index = fixture.index as unknown as MatchupsIndex;
  const games = buildTeamSchedule(TEAM, fixture.week as unknown as Matchup[]);
  return (
    <div className="max-w-5xl mx-auto px-4 py-8 space-y-4">
      <h1 className="text-2xl font-bold">Live cards fixture: {TEAM} schedule</h1>
      <ScheduleSection team={TEAM} games={games} generatedAt={index.generated_at} />
    </div>
  );
}
