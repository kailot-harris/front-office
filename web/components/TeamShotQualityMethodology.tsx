/**
 * Rolling shot quality method (front-office#327, MB-3) on /momentum/methodology.
 * Read from momentum_board.json's methods.team_shot_quality and
 * team_shot_quality.league (the board's own producer), so the commit-pinned
 * momentum_methodology.json study file is not touched.
 */
import React from 'react';
import type { TeamShotQualityBlock, TeamShotQualityMethods } from '@/lib/momentumTypes';

const pct = (v: number | null) => (v === null ? 'not available' : `${(v * 100).toFixed(1)}%`);

export const TeamShotQualityMethodology: React.FC<{
  methods: TeamShotQualityMethods;
  league: TeamShotQualityBlock['league'];
}> = ({ methods, league }) => (
  <section
    aria-labelledby="team-shot-quality-method"
    data-testid="team-shot-quality-methodology"
    className="space-y-3 rounded-xl border border-slate-800 bg-surface-raised/60 p-4 text-sm leading-relaxed text-slate-300"
  >
    <h2 id="team-shot-quality-method" className="text-lg font-semibold text-slate-100">
      Shot quality, both ends
    </h2>
    <p>{methods.definition}</p>
    <p>{methods.zones}</p>
    <p>{methods.windows}</p>
    <h3 className="font-semibold text-slate-100">Shrinkage on the 5- and 10-game windows</h3>
    <p>{methods.shrinkage.windows}</p>
    <ul className="list-disc space-y-1 pl-5" data-testid="team-shot-quality-shrinkage-rules">
      <li>{methods.shrinkage.xefg}</li>
      <li>{methods.shrinkage.defensive_gap}</li>
      <li>{methods.shrinkage.offensive_gap}</li>
    </ul>
    <p>{methods.shrinkage.form}</p>
    <p>{methods.shrinkage.target_season}</p>
    <p>{methods.shrinkage.published}</p>
    <h3 className="font-semibold text-slate-100">Interval</h3>
    <p>
      Level: {Math.round(methods.interval.level * 100)}% (z = {methods.interval.z}). {methods.interval.method}{' '}
      {methods.interval.reading}
    </p>
    <h3 className="font-semibold text-slate-100">Ranks</h3>
    <p>{methods.ranks}</p>
    <p data-testid="team-shot-quality-league-values">
      League this season: expected eFG% {pct(league.by_window.season?.xefg ?? null)}, actual{' '}
      {pct(league.by_window.season?.actual_efg ?? null)}, from {league.total_attempts ?? 'an unknown number of'}{' '}
      field-goal attempts.
    </p>
    <p>{methods.actual_vs_box}</p>
    <p>{methods.nulls}</p>
  </section>
);
