import { getTeamsData, getPlayoffBracketData } from '@/lib/data';
import { RetrospectiveClient } from '@/components/RetrospectiveClient';

export const metadata = {
  title: '2026 Season Retrospective',
  description:
    'Championship result and model variant descriptions for the 2026 season.',
};

export default function RetrospectivePage() {
  const teams = getTeamsData();
  const bracketData = getPlayoffBracketData();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <RetrospectiveClient teams={teams} bracketData={bracketData} />
    </div>
  );
}
