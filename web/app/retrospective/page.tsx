import { getTeamsData, getPlayoffBracketData, getPayloadGeneratedAt } from '@/lib/data';
import { RetrospectiveClient } from '@/components/RetrospectiveClient';
import { DataStamp } from '@/components/DataStamp';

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
      <RetrospectiveClient
        teams={teams}
        bracketData={bracketData}
        dataStamp={<DataStamp generatedAt={getPayloadGeneratedAt('playoff_bracket_2026.json')} source="ESPN box scores via wehoop (SportsDataverse, CC BY 4.0)" />}
      />
    </div>
  );
}
