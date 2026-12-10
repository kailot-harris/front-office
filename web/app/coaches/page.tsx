import type { Metadata } from 'next';
import { getCoachingStaffs } from '@/lib/data';
import CoachingClient from '@/components/coaching/CoachingClient';
import { HowToRead } from '@/components/HowToRead';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';

export const metadata: Metadata = {
  title: 'Coaching Staffs & Manager Tendencies',
  description:
    'Every MLB club’s manager and coaching staff from the MLB Stats API, with manager records and measured in-game tendencies: pitchers used, pinch hitters, intentional walks, sacrifice bunts and stolen-base attempts per game.',
};

export default function CoachesPage() {
  const data = getCoachingStaffs();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <div>
        <h1 className="text-3xl font-black tracking-tight text-slate-100">
          <span className="text-fo-accent">MLB</span> Coaching Staffs
        </h1>
        <DataFreshness generatedAt={data?.generated_at} source={DATA_SOURCES.coaching} />
        <p className="text-slate-400 text-sm mt-1">
          Each club’s manager and coaches as MLB lists them today, the manager’s record, and how often his
          club made the in-game moves a manager decides.
        </p>
        <div className="max-w-2xl mt-4">
          <HowToRead pageKey="coaches">
            Staffs are the MLB Stats API listing on {data?.staff_as_of ?? 'the build date'}, so a new hire
            shows before he has managed a game. Records are regular season only, credited game by game to
            the manager MLB listed on each game date, from {data?.history_start_season ?? 'the history start'}{' '}
            on; a career that starts in that season may go back further. Tendencies are per-game rates from
            each {data?.season ?? ''} box score, next to the league rate, and are shown only for at least{' '}
            {data?.min_games ?? ''} games. They describe what the club did under that manager, which also
            reflects the roster he had.
          </HowToRead>
        </div>
      </div>

      {data ? (
        <CoachingClient data={data} />
      ) : (
        <p className="text-sm text-slate-400" data-testid="coaching-empty">
          The coaching dataset has not been built yet.
        </p>
      )}
    </div>
  );
}
