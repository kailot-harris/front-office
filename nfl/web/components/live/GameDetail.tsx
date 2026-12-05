'use client';

/**
 * Full-width detail panel for the one live game the reader is following, with
 * five tabs: game flow, box score, team stats, drives, and key moments.
 * Everything is read or computed in the browser from the ESPN summary
 * (drives, plays, box score); nothing is stored.
 */
import React, { useEffect, useMemo, useState } from 'react';
import type { BoxTeam, LiveDrive, LiveGame, LivePlay, TeamStatLine } from '@/lib/live/espnAdapter';
import { TEAM_STATS } from '@/lib/live/espnAdapter';
import { liveHomeWp } from '@/lib/live/liveWp';
import { formatClock, gameSecondsAt, periodLabel, periodStartGameSec, REGULATION_GAME_SEC, REGULATION_PERIODS } from '@/lib/live/liveClock';
import { keyMoments, type Run } from '@/lib/live/keyMoments';
import { useLiveSummary } from './useLiveFeed';
import { detectQbChange, type LiveQbRosters, type QbChangeState } from '@/lib/live/qbChange';

export const DETAIL_TABS = [
  { id: 'flow', label: 'Game flow' },
  { id: 'box', label: 'Box score' },
  { id: 'team', label: 'Team stats' },
  { id: 'drives', label: 'Drives' },
  { id: 'moments', label: 'Key moments' },
] as const;
export type DetailTab = (typeof DETAIL_TABS)[number]['id'];

export interface GameDetailProps {
  gameId: string;
  live: LiveGame;
  homeAbbr: string;
  awayAbbr: string;
  /** live_qb_rosters.json; when present, a badge shows if a backup quarterback has taken over (NFL_analytics#282). */
  qbRosters?: LiveQbRosters | null;
  margin: number;
  sigma: number;
  /** The card's live number comes from the situation-aware model; this panel's curves stay score-and-clock. */
  situationModel?: boolean;
  /** Called with which teams have an active QB change, so the card's live number can apply the fitted shift. */
  onQbChange?: (flags: { home: boolean; away: boolean }) => void;
}

const playClock = (p: { period: number; clockSec: number }) => `${periodLabel(p.period)} ${formatClock(p.clockSec)}`;

const th = 'px-1 py-1 font-semibold text-slate-400 text-right whitespace-nowrap';
const td = 'px-1 py-0.5 text-right tabular-nums whitespace-nowrap';
// The name column stays put while the stats scroll sideways on a narrow screen.
const sticky = 'sticky left-0 z-10 bg-surface-raised';
const tdName = `px-1.5 py-0.5 text-left whitespace-nowrap ${sticky}`;
const thName = `${th} text-left ${sticky}`;

function WholeGameCurve({ plays, margin, sigma, label }: { plays: LivePlay[]; margin: number; sigma: number; label: string }) {
  const pts = plays.map((p) => ({
    x: gameSecondsAt(p.period, p.clockSec),
    y: liveHomeWp({ state: 'in', lead: p.homeScore - p.awayScore, period: p.period, clockSec: p.clockSec, margin, sigma }),
  }));
  if (pts.length < 2) return null;
  const maxX = Math.max(REGULATION_GAME_SEC, ...pts.map((p) => p.x));
  const W = 600;
  const H = 120;
  const d = pts.map((p, i) => `${i === 0 ? 'M' : 'L'}${((p.x / maxX) * W).toFixed(1)},${((1 - p.y) * H).toFixed(1)}`).join(' ');
  return (
    <svg viewBox={`0 0 ${W} ${H}`} className="w-full h-32" role="img" aria-label={label}>
      {Array.from({ length: REGULATION_PERIODS - 1 }, (_, i) => i + 2).map((q) => {
        const x = (periodStartGameSec(q) * W) / maxX;
        return <line key={q} x1={x} x2={x} y1={0} y2={H} stroke="currentColor" className="text-slate-800" />;
      })}
      <line x1={0} x2={W} y1={H / 2} y2={H / 2} stroke="currentColor" className="text-slate-700" strokeDasharray="3 3" />
      <path d={d} fill="none" stroke="currentColor" className="text-emerald-400" strokeWidth={1.5} />
    </svg>
  );
}

const NOISE = new Set(['Timeout', 'Official Timeout', 'End Period', 'Two-minute warning']);

function FlowTab({ plays, margin, sigma, homeAbbr, situationModel }: { plays: LivePlay[]; margin: number; sigma: number; homeAbbr: string; situationModel: boolean }) {
  const recent = plays.filter((p) => !NOISE.has(p.type)).slice(-12).reverse();
  return (
    <div className="space-y-2">
      <div className="text-[11px] text-slate-500 font-mono">{homeAbbr} win probability, whole game (above the line favors {homeAbbr})</div>
      <WholeGameCurve plays={plays} margin={margin} sigma={sigma} label={`${homeAbbr} win probability over the whole game`} />
      {situationModel && (
        <div className="text-[11px] text-slate-500 font-mono" data-testid="flow-curve-note">
          This curve uses the score and the time left only; the live number on the card also uses down, distance, field position, possession and timeouts.
        </div>
      )}
      {recent.length === 0 ? (
        <div className="text-xs text-slate-400">No plays yet.</div>
      ) : (
        <ul className="text-xs text-slate-300 space-y-0.5" data-testid="recent-plays">
          {recent.map((p) => (
            <li key={p.seq} className="font-mono">
              <span className="text-slate-500">{playClock(p)}</span>
              {p.downDistance && <span className="text-slate-400"> {p.downDistance}{p.ballOn ? ` at ${p.ballOn}` : ''}:</span>} {p.text}{' '}
              <span className="text-slate-500">
                ({p.awayScore}-{p.homeScore})
              </span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function BoxTeamTables({ team }: { team: BoxTeam }) {
  const cats = team.categories.filter((c) => c.rows.length > 0);
  return (
    <div className="space-y-3 min-w-0" data-testid={`box-${team.abbr}`}>
      <div className="text-sm font-bold text-white">{team.abbr}</div>
      {cats.length === 0 && <div className="text-xs text-slate-400">No stats yet.</div>}
      {cats.map((c) => (
        <div key={c.name} className="overflow-x-auto">
          <table className="w-full text-xs font-mono text-slate-300" data-testid={`box-${team.abbr}-${c.name}`}>
            <thead>
              <tr>
                <th className={thName}>{c.label}</th>
                {c.columns.map((h, i) => (
                  <th key={i} className={th}>
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {c.rows.map((r) => (
                <tr key={r.id} className="border-t border-slate-800/60">
                  <td className={tdName}>{r.name}</td>
                  {r.stats.map((v, i) => (
                    <td key={i} className={td}>
                      {v}
                    </td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ))}
    </div>
  );
}

function TeamStatsTab({ lines, awayId }: { lines: TeamStatLine[]; awayId: string }) {
  const ordered = [...lines].sort((a, b) => Number(b.teamId === awayId) - Number(a.teamId === awayId));
  return (
    <div className="overflow-x-auto">
      <table className="w-full max-w-xl text-xs font-mono text-slate-300" data-testid="team-stats">
        <thead>
          <tr>
            <th className={thName}>Stat</th>
            {ordered.map((l) => (
              <th key={l.teamId} className={th}>
                {l.abbr}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {TEAM_STATS.map((s) => (
            <tr key={s.name} className="border-t border-slate-800/60">
              <td className={tdName}>{s.label}</td>
              {ordered.map((l) => (
                <td key={l.teamId} className={td}>
                  {l.stats[s.name] ?? '–'}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function DrivesTab({ drives }: { drives: LiveDrive[] }) {
  if (drives.length === 0) return <div className="text-xs text-slate-400">No drives yet.</div>;
  const latest = [...drives].reverse();
  return (
    <div className="overflow-x-auto">
      <table className="w-full text-xs font-mono text-slate-300" data-testid="drives">
        <thead>
          <tr>
            <th className={thName}>Team</th>
            {['Qtr', 'Start', 'From', 'Plays', 'Yds', 'Time', 'Result'].map((h) => (
              <th key={h} className={th}>
                {h}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {latest.map((d) => (
            <tr key={d.id} className={`border-t border-slate-800/60 ${d.isScore ? 'text-emerald-300' : ''}`}>
              <td className={`${tdName} font-bold`}>{d.abbr}</td>
              <td className={td}>{d.period != null ? periodLabel(d.period) : '–'}</td>
              <td className={td}>{d.startClock || '–'}</td>
              <td className={td}>{d.startText || '–'}</td>
              <td className={td}>{d.plays ?? '–'}</td>
              <td className={td}>{d.yards ?? '–'}</td>
              <td className={td}>{d.time || '–'}</td>
              <td className={`${td} text-left`}>{d.inProgress ? <span className="text-amber-300">In progress</span> : d.result || '–'}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function MomentsTab({
  plays, margin, sigma, homeAbbr, awayAbbr, abbrById,
}: { plays: LivePlay[]; margin: number; sigma: number; homeAbbr: string; awayAbbr: string; abbrById: Record<string, string> }) {
  const km = useMemo(() => keyMoments(plays, margin, sigma), [plays, margin, sigma]);
  const abbr = (s: 'home' | 'away') => (s === 'home' ? homeAbbr : awayAbbr);
  const runText = (r: Run) => `${abbr(r.side)} ${r.points}-0 (${playClock({ period: r.fromPeriod, clockSec: r.fromClockSec })} to ${playClock({ period: r.toPeriod, clockSec: r.toClockSec })})`;
  const chip = 'px-2 py-0.5 rounded-full bg-slate-500/10 text-slate-300 border border-slate-700';
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap gap-1.5 text-[11px] font-mono">
        <span className={chip}>Lead changes: {km.leadChanges}</span>
        <span className={chip}>Times tied: {km.ties}</span>
        {(['away', 'home'] as const).map((s) => (
          <span key={s} className={chip}>
            {abbr(s)} largest lead: {km.largestLead[s] ? `${km.largestLead[s]!.lead} (${playClock(km.largestLead[s]!)})` : 'none'}
          </span>
        ))}
        {km.currentRun && <span className="px-2 py-0.5 rounded-full bg-emerald-500/10 text-emerald-300 border border-emerald-500/30">Unanswered now: {runText(km.currentRun)}</span>}
        {km.biggestRun && <span className={chip}>Biggest unanswered streak: {runText(km.biggestRun)}</span>}
        <span className={chip}>Turnovers: {km.turnovers.length}</span>
      </div>
      <div>
        <div className="text-[11px] text-slate-500 font-mono mb-1">Biggest win probability swings</div>
        {km.swings.length === 0 ? (
          <div className="text-xs text-slate-400">No scoring yet.</div>
        ) : (
          <ol className="text-xs text-slate-300 space-y-1" data-testid="key-swings">
            {km.swings.map((s) => {
              const toward = s.delta >= 0 ? homeAbbr : awayAbbr;
              return (
                <li key={s.seq} className="font-mono">
                  <span className={s.delta >= 0 ? 'text-emerald-300' : 'text-slate-200'}>
                    {toward} +{Math.abs(s.delta * 100).toFixed(1)}% win probability
                  </span>{' '}
                  <span className="text-slate-500">{playClock(s)}</span> {s.text}{' '}
                  <span className="text-slate-500">
                    ({s.awayScore}-{s.homeScore}, {homeAbbr} {Math.round(s.wpAfter * 100)}%)
                  </span>
                </li>
              );
            })}
          </ol>
        )}
      </div>
      {km.turnovers.length > 0 && (
        <div>
          <div className="text-[11px] text-slate-500 font-mono mb-1">Turnovers</div>
          <ul className="text-xs text-slate-300 space-y-1" data-testid="key-turnovers">
            {km.turnovers.map((t) => (
              <li key={t.seq} className="font-mono">
                <span className="text-slate-500">{playClock(t)}</span> {t.teamId && abbrById[t.teamId] ? <span className="font-bold">{abbrById[t.teamId]}: </span> : null}
                {t.text}
              </li>
            ))}
          </ul>
        </div>
      )}
      <p className="text-[11px] text-slate-500 max-w-3xl">
        Win probability here uses the score and the time left only; it does not know down, distance, field position or who has the ball, so
        a swing shows up when points go on the board.
      </p>
    </div>
  );
}

export function GameDetail({ gameId, live, homeAbbr, awayAbbr, margin, sigma, situationModel = false, qbRosters = null, onQbChange }: GameDetailProps) {
  const [tab, setTab] = useState<DetailTab>('flow');
  const summary = useLiveSummary(live.eventId, live.state);
  // Away team first, matching the "AWAY @ HOME" order used on the cards.
  const teams = useMemo(() => {
    const t = summary.box?.teams ?? [];
    return [...t].sort((a, b) => Number(a.teamId === live.home.espnId) - Number(b.teamId === live.home.espnId));
  }, [summary.box, live.home.espnId]);
  const abbrById = useMemo(() => ({ [live.home.espnId]: homeAbbr, [live.away.espnId]: awayAbbr }), [live.home.espnId, live.away.espnId, homeAbbr, awayAbbr]);
  const ready = summary.status !== 'loading';
  // In-game QB change, from the plays so far (same rule as the R back-test). The card's live
  // number applies the fitted shift (contract section 5); this panel's curves are not adjusted.
  const qbChanges = useMemo(() => {
    if (!qbRosters) return [] as { abbr: string; state: QbChangeState }[];
    const min = qbRosters.qb_change.min_consecutive_passes;
    const out: { abbr: string; state: QbChangeState }[] = [];
    for (const [abbr, espnId] of [[awayAbbr, live.away.espnId], [homeAbbr, live.home.espnId]] as const) {
      const roster = qbRosters.teams[abbr];
      if (!roster) continue;
      const state = detectQbChange(summary.plays, espnId, roster, min);
      if (state.active && state.backup) out.push({ abbr, state });
    }
    return out;
  }, [qbRosters, summary.plays, homeAbbr, awayAbbr, live.home.espnId, live.away.espnId]);
  const homeChange = qbChanges.some((c) => c.abbr === homeAbbr);
  const awayChange = qbChanges.some((c) => c.abbr === awayAbbr);
  useEffect(() => {
    onQbChange?.({ home: homeChange, away: awayChange });
  }, [onQbChange, homeChange, awayChange]);

  return (
    <section className="bg-surface-raised border border-slate-800 rounded-xl p-4 space-y-3" data-testid={`live-detail-${gameId}`} aria-label={`${awayAbbr} at ${homeAbbr} game detail`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="font-mono text-white text-sm">
          <span className="font-bold">{awayAbbr}</span> {live.away.score} <span className="text-slate-500">@</span> <span className="font-bold">{homeAbbr}</span> {live.home.score}{' '}
          <span className="text-xs text-slate-400">{live.detail}</span>
          {qbChanges.map(({ abbr, state }) => (
            <span
              key={abbr}
              data-testid={`qb-change-${abbr}`}
              className="ml-2 text-[11px] font-mono uppercase px-2 py-0.5 rounded-full bg-sky-500/10 text-sky-300 border border-sky-500/30"
            >
              {abbr} QB change: {state.backup} in for {state.starter}
            </span>
          ))}
        </div>
        {live.situation && (
          <div className="text-xs font-mono text-slate-400" data-testid="situation">
            {live.situation.possession && abbrById[live.situation.possession] ? `${abbrById[live.situation.possession]} ball` : ''}
            {live.situation.downDistance ? `, ${live.situation.downDistance}` : ''}
            {live.situation.ballOn ? ` at ${live.situation.ballOn}` : ''}
            {live.situation.redZone && <span className="ml-1.5 text-rose-300">Red zone</span>}
          </div>
        )}
      </div>
      <div role="tablist" aria-label="Game detail views" className="flex flex-wrap gap-1 border-b border-slate-800">
        {DETAIL_TABS.map((t) => (
          <button
            key={t.id}
            type="button"
            role="tab"
            id={`tab-${gameId}-${t.id}`}
            aria-selected={tab === t.id}
            aria-controls={`panel-${gameId}`}
            onClick={() => setTab(t.id)}
            className={`px-3 py-1.5 text-xs font-mono -mb-px border-b-2 ${tab === t.id ? 'border-emerald-400 text-white' : 'border-transparent text-slate-400 hover:text-slate-200'}`}
          >
            {t.label}
          </button>
        ))}
      </div>
      <div role="tabpanel" id={`panel-${gameId}`} aria-labelledby={`tab-${gameId}-${tab}`}>
        {summary.status === 'unavailable' && <div className="text-xs text-slate-400 mb-2">Play-by-play unavailable right now; retrying.</div>}
        {summary.status === 'loading' && <div className="text-xs text-slate-400">Loading play-by-play…</div>}
        {tab === 'flow' && ready && <FlowTab plays={summary.plays} margin={margin} sigma={sigma} homeAbbr={homeAbbr} situationModel={situationModel} />}
        {tab === 'box' && ready && (teams.length === 2 ? (
          <div className="grid gap-4 xl:grid-cols-2">
            {teams.map((t) => (
              <BoxTeamTables key={t.teamId} team={t} />
            ))}
          </div>
        ) : (
          <div className="text-xs text-slate-400">Box score not available yet.</div>
        ))}
        {tab === 'team' && ready && (summary.teamStats ? <TeamStatsTab lines={summary.teamStats} awayId={live.away.espnId} /> : <div className="text-xs text-slate-400">Team stats not available yet.</div>)}
        {tab === 'drives' && ready && <DrivesTab drives={summary.drives} />}
        {tab === 'moments' && ready && <MomentsTab plays={summary.plays} margin={margin} sigma={sigma} homeAbbr={homeAbbr} awayAbbr={awayAbbr} abbrById={abbrById} />}
      </div>
    </section>
  );
}
