import React from 'react';

/**
 * Stands where the clutch figures and the per-player spray charts and strike zone maps were.
 * The raw files in the repo (clutch_leverage_metrics.json, spatial_index.json, spatial/<id>.json)
 * still hold numbers drawn by a random generator since removed from the R code, so no page
 * reads them until they are rebuilt from real data. The spatial charts page uses the same note:
 * statcast_spatial_analytics.json holds two days of April 2024, not the 2026 season.
 */
export function PlayerFiguresUnderConstruction({ children }: { children: React.ReactNode }) {
  return (
    <div
      data-testid="player-figures-under-construction"
      className="rounded-xl border border-amber-500/30 bg-surface-raised/50 p-5 text-sm text-slate-300"
    >
      <p className="font-bold text-amber-300">Under construction</p>
      <p className="mt-1">{children}</p>
    </div>
  );
}
