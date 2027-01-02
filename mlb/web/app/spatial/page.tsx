import React from 'react';
import { Metadata } from 'next';
import { PlayerFiguresUnderConstruction } from '@/components/PlayerFiguresUnderConstruction';

export const metadata: Metadata = {
  title: { absolute: 'MLB Spatial Charts (under construction) | MLB Analytics' },
  description: 'The MLB spatial charts page is being rebuilt from full-season data.',
};

export default function SpatialPage() {
  return (
    <div className="min-h-screen bg-surface text-slate-100 p-4 md:p-8">
      <div className="max-w-3xl mx-auto space-y-4">
        <h1 className="text-2xl md:text-3xl font-extrabold text-white tracking-tight">
          <span className="text-sky-400">MLB</span> Spatial Charts
        </h1>
        <PlayerFiguresUnderConstruction>
          The charts on this page came from two days of April 2024, not the 2026 season. They are off this site while we
          rebuild them.
        </PlayerFiguresUnderConstruction>
      </div>
    </div>
  );
}
