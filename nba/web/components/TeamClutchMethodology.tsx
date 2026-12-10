/**
 * Team clutch exposure method (front-office#326, MB-2) on /momentum/methodology.
 * Read from momentum_board.json's methods.team_clutch and team_clutch.league (the
 * board's own producer), so the commit-pinned momentum_methodology.json study file
 * is not touched.
 */
import React from 'react';
import type { TeamClutchLeague, TeamClutchMethods } from '@/lib/momentumTypes';

const pct = (v: number | null) => (v === null ? 'not available' : `${(v * 100).toFixed(1)}%`);

export const TeamClutchMethodology: React.FC<{ methods: TeamClutchMethods; league: TeamClutchLeague }> = ({
  methods,
  league,
}) => (
  <section
    aria-labelledby="team-clutch-method"
    data-testid="team-clutch-methodology"
    className="space-y-3 rounded-xl border border-slate-800 bg-surface-raised/60 p-4 text-sm leading-relaxed text-slate-300"
  >
    <h2 id="team-clutch-method" className="text-lg font-semibold text-slate-100">
      Team clutch exposure
    </h2>
    <p>{methods.definition}</p>
    <p>{methods.windows}</p>
    <p>{methods.possessions}</p>
    <p>{methods.net_rating}</p>
    <h3 className="font-semibold text-slate-100">Interval</h3>
    <p>
      Level: {Math.round(methods.interval.level * 100)}% (z = {methods.interval.z}). {methods.interval.method}
      {methods.interval.per_possession_sd !== null && (
        <> This season s = {methods.interval.per_possession_sd} points per possession, from {league.clutch_team_games_for_sd} clutch team-games.</>
      )}{' '}
      {methods.interval.reading}
    </p>
    <h3 className="font-semibold text-slate-100">Ranks</h3>
    <p>{methods.ranks}</p>
    <h3 className="font-semibold text-slate-100">Change from last season, against the league</h3>
    <p>{methods.yoy_rebasing}</p>
    <p data-testid="team-clutch-league-values">
      League values used: clutch win % {pct(league.clutch_win_pct_this_season)} in {league.this_season} and{' '}
      {pct(league.clutch_win_pct_last_season)} in {league.last_season} ({league.last_season_scope}).
    </p>
    <p>{methods.nulls}</p>
  </section>
);
