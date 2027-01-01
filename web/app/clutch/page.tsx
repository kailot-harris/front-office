import React from 'react';
import { Metadata } from 'next';
import { PlayerFiguresUnderConstruction } from '@/components/PlayerFiguresUnderConstruction';

export const metadata: Metadata = {
  title: { absolute: 'MLB Clutch (under construction) | MLB Analytics' },
  description: 'The MLB clutch page is being rebuilt from sources we can cite.',
};

export default function ClutchPage() {
  return (
    <div className="min-h-screen bg-surface text-slate-100 p-4 md:p-8">
      <div className="max-w-3xl mx-auto space-y-4">
        <h1 className="text-2xl md:text-3xl font-extrabold text-white tracking-tight">
          <span className="text-sky-400">MLB</span> Clutch
        </h1>
        <PlayerFiguresUnderConstruction>
          Late-game hitting, leverage, win probability and inherited-runner figures are off this site while we rebuild
          them from sources we can cite.
        </PlayerFiguresUnderConstruction>
      </div>
    </div>
  );
}
