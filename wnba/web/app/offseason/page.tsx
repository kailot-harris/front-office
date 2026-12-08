import { Metadata } from 'next';
import { getOffseasonMonitorData, getPayloadGeneratedAt } from '@/lib/data';
import { OffseasonMonitorClient } from '@/components/OffseasonMonitorClient';
import { DataStamp } from '@/components/DataStamp';

export const metadata: Metadata = {
  title: 'Offseason Moves: 2026-27 Monitor',
  description:
    'Weekly state-diff intelligence engine tracking confirmed transactions, reported rumors, CBA hard cap metrics, and 2027 model baseline priors.',
};

export default function OffseasonMonitorPage() {
  const dataset = getOffseasonMonitorData();

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      <OffseasonMonitorClient
        initialDataset={dataset}
        dataStamp={<DataStamp generatedAt={getPayloadGeneratedAt('offseason_monitor.json')} source="WNBA.com, ESPN and Unrivaled transaction pages" />}
      />
    </div>
  );
}
