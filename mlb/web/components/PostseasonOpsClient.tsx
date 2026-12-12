'use client';

import React, { useState, useMemo, useCallback } from 'react';
import Link from 'next/link';
import { PostseasonOpsData, WorldSeriesData } from '@/lib/types';
import {
  Trophy,
  Award,
  Download,
  Swords,
} from 'lucide-react';
import { TeamLogo } from '@/components/TeamLogo';
import { exportToCsv } from '@/lib/exportToCsv';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { FollowedTeamMark, MlbFollowedStyles, followedRow, useMlbFollowed } from '@/components/myTeams/MlbMyTeams';
import type { Matchup } from '@/lib/matchupTypes';
import { useDetailQuery } from '@/components/fo-shared/DetailPanel';
import { GameDetailPanel, gameViewFromWorldSeries } from '@/components/gameDetail/GamePanel';

interface PostseasonOpsClientProps {
  /** Only the simulated bracket is read here. */
  data: Pick<PostseasonOpsData, 'bracket'>;
  worldSeries?: WorldSeriesData | null;
  /** The World Series games' rows from matchups/week-NN.json, matched on game_pk. */
  worldSeriesMatchups?: Matchup[];
}

/** "Oct 23" — the banner never needs the year, every game is in-season. */
const formatSeriesDate = (iso: string): string =>
  new Date(`${iso}T12:00:00Z`).toLocaleDateString('en-US', {
    month: 'short',
    day: 'numeric',
    timeZone: 'UTC',
  });

export const PostseasonOpsClient: React.FC<PostseasonOpsClientProps> = ({ data, worldSeries, worldSeriesMatchups }) => {
  const ws = worldSeries ?? null;
  // My Teams (front-office#316): followed MLB teams; none on the server and first paint.
  const { isFollowed } = useMlbFollowed();

  // A World Series game opens in the shared detail panel through ?game=<game_pk>.
  const { target: detailTarget, open: openDetail, close: closeDetail } = useDetailQuery();
  const [returnFocusEl, setReturnFocusEl] = useState<HTMLElement | null>(null);
  const detailGameId = detailTarget?.kind === 'game' ? detailTarget.id : null;
  const detailGame = useMemo(() => {
    if (!ws || detailGameId === null) return null;
    const g = ws.games.find((x) => String(x.game_pk) === detailGameId);
    if (!g) return null;
    const row = worldSeriesMatchups?.find((m) => m.game_pk === g.game_pk) ?? null;
    return gameViewFromWorldSeries(g, ws, row);
  }, [ws, detailGameId, worldSeriesMatchups]);
  const openGame = useCallback(
    (gamePk: number, trigger: HTMLElement) => {
      setReturnFocusEl(trigger);
      openDetail({ kind: 'game', id: String(gamePk) });
    },
    [openDetail]
  );

  const alSeeds = useMemo(
    () => data.bracket.filter((t) => t.league === 'AL').sort((a, b) => a.seed - b.seed),
    [data.bracket]
  );
  const nlSeeds = useMemo(
    () => data.bracket.filter((t) => t.league === 'NL').sort((a, b) => a.seed - b.seed),
    [data.bracket]
  );

  const wsLeader = useMemo(() => {
    return [...data.bracket].sort((a, b) => b.pct_ws - a.pct_ws)[0];
  }, [data.bracket]);

  const wsSummaryLine = useMemo(() => {
    if (!ws) return '';
    const { home_field: hfa, challenger: chal } = ws;
    const hostLine = `Games 1, 2, 6, and 7 at ${ws.games[0]?.venue_name} (${hfa.team} HCA), Games 3, 4, and 5 at ${
      ws.games.find((g) => g.home_team === chal.team)?.venue_name ?? 'the challenger’s park'
    }.`;

    if (ws.status === 'scheduled') {
      return `${chal.team_name} face ${hfa.team_name} in the ${ws.format.toLowerCase()} Fall Classic. ${hostLine}`;
    }

    const champ = ws.champion === hfa.team ? hfa : ws.champion === chal.team ? chal : null;
    if (champ) {
      const runnerUp = champ.team === hfa.team ? chal : hfa;
      return `${champ.team_name} win the ${ws.title} ${champ.wins}–${runnerUp.wins} over the ${runnerUp.team_name}.`;
    }

    const leader = hfa.wins === chal.wins ? null : hfa.wins > chal.wins ? hfa : chal;
    const state = leader
      ? `${leader.team_name} lead ${Math.max(hfa.wins, chal.wins)}–${Math.min(hfa.wins, chal.wins)}`
      : `Series tied ${hfa.wins}–${chal.wins}`;
    return `${state} after ${ws.games_played} of up to ${ws.games_scheduled} games. ${hostLine}`;
  }, [ws]);

  const bracketColumns = [
    { key: 'seed', label: 'Seed' },
    { key: 'team_name', label: 'Club' },
    { key: 'division', label: 'Division' },
    { key: 'elo_rating', label: 'Elo' },
    { key: 'pct_ds', label: 'Make DS %' },
    { key: 'pct_lcs', label: 'Make LCS %' },
    { key: 'pct_pennant', label: 'Pennant %' },
    { key: 'pct_ws', label: 'Win WS %' },
  ];

  const handleExportAlBracket = () => {
    exportToCsv(alSeeds as unknown as Record<string, unknown>[], bracketColumns, 'al-postseason-bracket');
  };

  const handleExportNlBracket = () => {
    exportToCsv(nlSeeds as unknown as Record<string, unknown>[], bracketColumns, 'nl-postseason-bracket');
  };

  return (
    <div className="space-y-6">
      <MlbFollowedStyles />
        <div className="space-y-6">
          {/* Postseason Format Banner */}
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
            <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4 flex items-center gap-3.5">
              <TeamLogo team={wsLeader?.team} size="lg" />
              <div>
                <div className="text-xs text-slate-400 uppercase font-semibold">
                  Bracket Title Favorite
                </div>
                <div className="text-lg font-bold text-white"><TeamLink team={wsLeader?.team}>{wsLeader?.team_name}</TeamLink></div>
                <div className="text-xs text-amber-400 font-mono font-bold">
                  {wsLeader?.pct_ws.toFixed(1)}% World Series • {wsLeader?.pct_pennant.toFixed(1)}% Pennant
                </div>
              </div>
            </div>

            <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4">
              <div className="text-xs text-slate-400 uppercase font-semibold">Wild Card Series</div>
              <div className="text-lg font-bold text-white mt-0.5">Best-of-3 (3-0 Home)</div>
              <div className="text-xs text-slate-400 mt-0.5">
                Seeds 1 & 2 earn DS Byes; #3 hosts #6, #4 hosts #5
              </div>
            </div>

            <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4">
              <div className="text-xs text-slate-400 uppercase font-semibold">
                Division & League Series
              </div>
              <div className="text-lg font-bold text-white mt-0.5">DS (Bo5) • LCS (Bo7)</div>
              <div className="text-xs text-slate-400 mt-0.5">
                DS uses 2-2-1 home format; LCS & WS use 2-3-2 format
              </div>
            </div>

            <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-4">
              <div className="text-xs text-slate-400 uppercase font-semibold">
                Extra-Innings Rule
              </div>
              <div className="text-lg font-bold text-emerald-400 mt-0.5">Traditional Rules</div>
              <div className="text-xs text-slate-400 mt-0.5">
                No automatic ghost runner on 2nd in postseason play
              </div>
            </div>
          </div>

          {/* World Series Spotlight Banner — live series state from world_series.json */}
          {ws && (
            <div className="relative overflow-hidden rounded-2xl border border-amber-500/30 bg-gradient-to-r from-amber-500/10 via-surface-raised to-accent-500/10 p-6 shadow-2xl">
              <div className="flex flex-col xl:flex-row xl:items-center justify-between gap-6">
                <div className="flex items-center gap-4">
                  <div className="p-3 rounded-2xl bg-amber-500/20 text-amber-400 border border-amber-500/30">
                    <Trophy className="w-8 h-8" />
                  </div>
                  <div>
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="text-[11px] sm:text-[10px] font-extrabold uppercase tracking-widest px-2 py-0.5 rounded-full bg-amber-500/20 text-amber-300 border border-amber-500/30 font-mono">
                        Official {ws.season} Fall Classic
                      </span>
                      <span className={`text-[11px] sm:text-[10px] font-extrabold uppercase tracking-widest px-2 py-0.5 rounded-full border font-mono ${
                        ws.status === 'complete'
                          ? 'bg-emerald-500/20 text-emerald-300 border-emerald-500/30'
                          : ws.status === 'in_progress'
                            ? 'bg-rose-500/20 text-rose-300 border-rose-500/30'
                            : 'bg-slate-700/40 text-slate-300 border-slate-600/40'
                      }`}>
                        {ws.status === 'complete' ? 'Final' : ws.status === 'in_progress' ? 'Series Underway' : 'Upcoming'}
                      </span>
                      <span className="text-xs text-slate-400 font-mono">
                        {ws.format} · {formatSeriesDate(ws.start_date)} – {formatSeriesDate(ws.end_date)}
                      </span>
                    </div>
                    <h2 className="text-2xl font-black text-white mt-1">
                      {ws.title}: {ws.challenger.team_name} vs. {ws.home_field.team_name}
                    </h2>
                    <p className="text-xs text-slate-300 mt-1 max-w-2xl">{wsSummaryLine}</p>
                  </div>
                </div>

                <div className="flex items-center gap-4 flex-shrink-0">
                  <div className="flex items-center gap-3 bg-surface/80 border border-slate-800 rounded-xl px-4 py-3">
                    {[ws.challenger, ws.home_field].map((side, i) => (
                      <React.Fragment key={side.team}>
                        {i === 1 && <div className="text-xs font-black text-amber-400 px-1 font-mono">VS</div>}
                        <div className="flex items-center gap-2">
                          <TeamLogo team={side.team} size="md" />
                          <div className="text-left">
                            <div className="text-xs font-bold text-white"><TeamLink team={side.team}>{side.team}</TeamLink></div>
                            <div className={`text-lg font-black font-mono leading-none ${
                              ws.champion === side.team ? 'text-amber-400' : 'text-slate-200'
                            }`}>
                              {side.wins}
                            </div>
                          </div>
                        </div>
                      </React.Fragment>
                    ))}
                  </div>

                  <Link
                    href="/playoffs"
                    className="flex items-center gap-2 px-4 py-3 rounded-xl bg-gradient-to-r from-amber-500 to-amber-600 hover:from-amber-400 hover:to-amber-500 text-slate-950 font-bold text-xs uppercase tracking-wider transition-all shadow-lg shadow-amber-500/20 whitespace-nowrap"
                  >
                    <Swords className="w-4 h-4" />
                    <span>Simulate Series</span>
                  </Link>
                </div>
              </div>

              {/* Game-by-game strip: resolved games show the final line, the rest stay dimmed */}
              <div className="grid grid-cols-2 sm:grid-cols-4 xl:grid-cols-7 gap-2 mt-5">
                {ws.games.map((g) => {
                  const resolved = g.is_completed && g.home_score !== null && g.away_score !== null;
                  const winScore = resolved ? Math.max(g.home_score!, g.away_score!) : null;
                  const loseScore = resolved ? Math.min(g.home_score!, g.away_score!) : null;
                  const loser = resolved ? (g.winner === g.home_team ? g.away_team : g.home_team) : null;
                  return (
                    <button
                      type="button"
                      key={g.game_pk}
                      onClick={(e) => openGame(g.game_pk, e.currentTarget)}
                      data-testid="ws-game-open"
                      data-game-pk={g.game_pk}
                      className={`block w-full text-left rounded-xl border px-3 py-2 transition-colors hover:border-amber-400/60 focus:outline-none focus-visible:ring-2 focus-visible:ring-amber-400 ${
                        resolved
                          ? 'border-amber-500/30 bg-surface/80'
                          : 'border-slate-800 bg-surface/40 opacity-70'
                      }`}
                    >
                      <span className="flex items-center justify-between">
                        <span className="text-[11px] sm:text-[10px] font-extrabold uppercase tracking-widest text-slate-400 font-mono">
                          Gm {g.game_number}
                        </span>
                        <span className="text-[11px] sm:text-[10px] text-slate-400 font-mono">{formatSeriesDate(g.game_date)}</span>
                      </span>
                      {resolved ? (
                        <>
                          <span className="block mt-1 text-sm font-black text-white font-mono">
                            <span className="text-amber-400">{g.winner}</span> {winScore}
                            <span className="text-slate-400"> – </span>
                            {loseScore} <span className="text-slate-400">{loser}</span>
                          </span>
                          <span className="block text-[11px] sm:text-[10px] text-slate-400 mt-0.5">Final · {g.venue_name}</span>
                        </>
                      ) : (
                        <>
                          <span className="block mt-1 text-sm font-bold text-slate-300 font-mono">
                            {g.away_team} @ {g.home_team}
                          </span>
                          <span className="block text-[11px] sm:text-[10px] text-slate-400 mt-0.5">
                            {g.status_detail} · {(g.home_win_prob * 100).toFixed(0)}% {g.home_team}
                          </span>
                        </>
                      )}
                    </button>
                  );
                })}
              </div>
            </div>
          )}

          {/* AL & NL Bracket Matchup Cards */}
          <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
            {[
              { title: 'American League (AL) Postseason Field', seeds: alSeeds, badge: 'AL' },
              { title: 'National League (NL) Postseason Field', seeds: nlSeeds, badge: 'NL' },
            ].map((lg) => (
              <div
                key={lg.badge}
                className="bg-surface-raised/80 border border-slate-800 rounded-xl overflow-hidden shadow-xl"
              >
                <div className="p-4 bg-surface/80 border-b border-slate-800 flex items-center justify-between">
                  <h3 className="text-sm font-bold text-white flex items-center gap-2">
                    <Award className="w-4 h-4 text-amber-400" />
                    <span>{lg.title}</span>
                  </h3>
                  <div className="flex items-center gap-2">
                    <span className="text-xs font-mono px-2 py-0.5 rounded bg-indigo-500/15 text-indigo-300 border border-indigo-500/30">
                      Seeds 1–6
                    </span>
                    <button
                      type="button"
                      onClick={lg.badge === 'AL' ? handleExportAlBracket : handleExportNlBracket}
                      title="Export CSV"
                      aria-label="Export table as CSV"
                      data-export-exclude
                      className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
                    >
                      <Download className="w-3.5 h-3.5" />
                    </button>
                  </div>
                </div>

                <div className="overflow-x-auto">
                  <table className="w-full text-left border-collapse">
                    <thead>
                      <tr className="border-b border-slate-800 bg-surface/50 text-[11px] sm:text-[10px] font-bold uppercase tracking-wider text-slate-400">
                        <th className="py-2.5 px-3">Seed</th>
                        <th className="py-2.5 px-3">Club</th>
                        <th className="py-2.5 px-2 text-right">Elo</th>
                        <th className="py-2.5 px-2 text-right">Make DS</th>
                        <th className="py-2.5 px-2 text-right">Make LCS</th>
                        <th className="py-2.5 px-2 text-right">Pennant</th>
                        <th className="py-2.5 px-3 text-right text-amber-400">Win WS</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-800/60 text-xs">
                      {lg.seeds.map((t) => (
                        <tr key={t.team_id} {...followedRow(isFollowed(t.team), 'hover:bg-slate-800/40')}>
                          <td className="py-3 px-3 font-mono">
                            <span
                              className={`px-1.5 py-0.5 rounded font-bold ${
                                t.seed <= 2
                                  ? 'bg-emerald-500/20 text-emerald-300 border border-emerald-500/30'
                                  : 'bg-slate-800 text-slate-300'
                              }`}
                            >
                              #{t.seed} {t.seed <= 2 ? 'BYE' : 'WC'}
                            </span>
                          </td>
                          <td className="py-3 px-3">
                            <div className="flex items-center gap-2">
                              <TeamLogo team={t.team} size="sm" />
                              <div>
                                <div className="font-bold text-white"><TeamLink team={t.team}>{t.team_name}</TeamLink><FollowedTeamMark team={t.team} /></div>
                                <div className="text-[11px] sm:text-[10px] text-slate-400 font-mono">
                                  {t.wins.toFixed(1)} Proj W • {t.division}
                                </div>
                              </div>
                            </div>
                          </td>
                          <td className="py-3 px-2 text-right font-mono text-slate-300">
                            {t.elo_rating.toFixed(0)}
                          </td>
                          <td className="py-3 px-2 text-right font-mono text-slate-200">
                            {t.pct_ds.toFixed(1)}%
                          </td>
                          <td className="py-3 px-2 text-right font-mono text-slate-200">
                            {t.pct_lcs.toFixed(1)}%
                          </td>
                          <td className="py-3 px-2 text-right font-mono font-semibold text-indigo-300">
                            {t.pct_pennant.toFixed(1)}%
                          </td>
                          <td className="py-3 px-3 text-right font-mono font-bold text-amber-400">
                            {t.pct_ws.toFixed(1)}%
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>
            ))}
          </div>
        </div>

      {/* display:contents keeps the fixed panel out of space-y-6's sibling margin. */}
      <div className="contents">
        <GameDetailPanel
          gameId={detailGameId}
          game={detailGame}
          state={detailGame ? 'ready' : 'missing'}
          onClose={closeDetail}
          returnFocusTo={returnFocusEl}
        />
      </div>
    </div>
  );
};
