import React from 'react';
import fs from 'fs';
import path from 'path';
import { Metadata } from 'next';
import Link from 'next/link';
import { Coins, ArrowLeft, ShieldAlert } from 'lucide-react';
import { HowToRead } from '@/components/HowToRead';
import { DataStamp } from '@/components/DataStamp';
import { getPayloadGeneratedAt } from '@/lib/data';

const ARCHIVED_SNAPSHOT_FALLBACK_DATE = '2026-11-07';

function getCapSheetSnapshotDate(): string {
  try {
    const filePath = path.join(process.cwd(), 'public', 'data', 'cba_cap_sheet.json');
    if (typeof fs.existsSync === 'function' && fs.existsSync(filePath)) {
      const parsed = JSON.parse(fs.readFileSync(filePath, 'utf-8')) as { generated_at?: string };
      if (typeof parsed.generated_at === 'string' && parsed.generated_at.length >= 10) {
        return parsed.generated_at.slice(0, 10);
      }
    }
  } catch {
    // Fall back to the recorded archive date if the JSON cannot be read at runtime.
  }
  return ARCHIVED_SNAPSHOT_FALLBACK_DATE;
}

export const metadata: Metadata = {
  title: 'Payroll & Cap (Archived)',
  description:
    'The 2026 WNBA Payroll & Cap page (CBA salary cap rules) is an archived static snapshot (2026-11-07) pending integration with verified contract feeds.',
};

export default function CapSheetPage() {
  const snapshotDate = getCapSheetSnapshotDate();

  return (
    <div className="max-w-4xl mx-auto px-4 sm:px-6 lg:px-8 py-16 text-center space-y-6">
      <aside
        role="note"
        aria-label="Archived Static Snapshot"
        data-testid="archived-static-snapshot-banner"
        className="rounded-xl border border-amber-500/40 bg-amber-500/10 p-4 text-left"
      >
        <div className="flex items-start gap-3">
          <ShieldAlert className="w-5 h-5 text-amber-400 shrink-0 mt-0.5" />
          <div className="space-y-1 text-sm">
            <p className="font-bold text-amber-200 uppercase tracking-wide text-xs font-mono">
              Archived Static Snapshot
            </p>
            <p className="text-slate-200 leading-relaxed">
              Archived{' '}
              <time dateTime={snapshotDate} className="font-mono font-semibold text-white">
                {snapshotDate}
              </time>
              .
            </p>
          </div>
        </div>
      </aside>

      <div className="inline-flex items-center justify-center p-3 bg-amber-500/10 rounded-full border border-amber-500/20 text-amber-400">
        <Coins className="w-8 h-8" />
      </div>
      <div className="space-y-2">
        <div className="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-xs font-mono uppercase tracking-wider bg-amber-500/20 text-amber-300 border border-amber-500/30">
          <ShieldAlert className="w-3.5 h-3.5" />
          Page Archived Pending Live Data
        </div>
        <h1 className="text-3xl font-bold text-white tracking-tight">Payroll &amp; Cap</h1>
        <DataStamp generatedAt={getPayloadGeneratedAt('cba_cap_sheet.json')} source="WNBA CBA cap rules; rosters from ESPN via wehoop (SportsDataverse, CC BY 4.0)" />
        <p className="text-slate-400 max-w-xl mx-auto text-sm leading-relaxed">
          This feature has been archived pending integration with official WNBA contract feeds and verified payroll databases. Previously published player salary draws have been retired (GitHub issues #128, #140, #141).
        </p>
        <div className="flex justify-center">
          <HowToRead pageKey="cap-sheet">
            The salary figures this page used to show were simulated placeholders, not real
            contract data, so they were removed rather than left up looking authoritative. Nothing
            renders here until a verified payroll feed is wired in.
          </HowToRead>
        </div>
      </div>
      <div className="pt-4">
        <Link
          href="/"
          className="inline-flex items-center gap-2 px-4 py-2 text-sm font-medium rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-200 border border-slate-700 transition-colors"
        >
          <ArrowLeft className="w-4 h-4" />
          Back to Overview
        </Link>
      </div>
    </div>
  );
}
