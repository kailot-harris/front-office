import { Metadata } from 'next';
import { getTeamsData, getDiagnostics, getPostseasonOpsData } from '@/lib/data';
import { RetrospectiveClient } from '@/components/RetrospectiveClient';

export const metadata: Metadata = {
  title: { absolute: '2026 Season Retrospective & Calibration Audit | MLB Analytics' },
  description:
    'Full 2026 MLB season debrief evaluating Milwaukee Brewers championship metrics, and walk-forward Brier scores.',
};

export default function RetrospectivePage() {
  const teams = getTeamsData();
    const diagnostics = getDiagnostics();
  const postseasonOps = getPostseasonOpsData();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <RetrospectiveClient
        teams={teams}
                diagnostics={diagnostics}
        postseasonOps={postseasonOps}
      />
    </div>
  );
}
