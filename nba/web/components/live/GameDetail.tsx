'use client';

/**
 * Full-width detail panel for the one live game the reader is following, with
 * six tabs: game flow, box score, advanced box score, key moments, rotation
 * timeline, and hot & cold vs. season. Everything is computed in the browser
 * from the ESPN summary (play-by-play + box score); nothing is stored.
 */
import React, { useMemo, useState } from 'react';
import type { BoxPlayer, BoxTeam, LiveGame, LivePlay } from '@/lib/live/espnAdapter';
import { formatClock, gameSecondsAt, periodEndGameSec, periodLabel, periodStartGameSec, REGULATION_GAME_SEC } from '@/lib/live/liveClock';
import { advancedPlayers, advancedTeams, teamTotals } from '@/lib/live/boxStats';
import { keyMomentsFromWps, keyMomentsWithoutWp, playWps, SWING_COUNT, type KeyMoments, type PlayKind, type Run } from '@/lib/live/keyMoments';
import { LiveWpMethodLink } from './LiveWpMethodLink';
import type { PossessionContext, PossessionParams } from '@/lib/live/possession';
import { buildRotation, maxAbsPlusMinus, onCourtNow, type TeamRotation } from '@/lib/live/rotation';
import { hotCold, type SeasonLine } from '@/lib/live/hotCold';
import { computeInjuryAdjustment, type LivePlayerValues } from '@/components/fo-shared/live/wp/nbaLiveWp';
import { computeExcitementIndex } from '@/lib/live/excitement';
import { useLiveSummary } from './useLiveFeed';
import { PlayerName } from '@/components/playerDetail/PlayerName';

export const DETAIL_TABS = [
  { id: 'flow', label: 'Game flow' },
  { id: 'box', label: 'Box score' },
  { id: 'advanced', label: 'Advanced' },
  { id: 'moments', label: 'Key moments' },
  { id: 'rotation', label: 'Rotation' },
  { id: 'hotcold', label: 'Hot & cold' },
] as const;
export type DetailTab = (typeof DETAIL_TABS)[number]['id'];

export interface GameDetailProps {
  gameId: string;
  live: LiveGame;
  homeAbbr: string;
  awayAbbr: string;
  /** Pre-game margin the live model starts from; null: no projection, so no win probability is shown. */
  margin: number | null;
  sigma: number | null;
  /** Possession term inputs; without them the curve and key moments are score-only. */
  possession?: PossessionParams;
  /** R-exported player values for late scratch & official ruled-out adjustments (#352). */
  playerValues?: LivePlayerValues | null;
  season: Readonly<Record<string, SeasonLine>>;
}

const pct1 = (x: number | null) => (x == null ? '–' : `${(x * 100).toFixed(1)}`);
const fix1 = (x: number | null) => (x == null ? '–' : x.toFixed(1));
const signedInt = (x: number) => (x > 0 ? `+${x}` : String(x));
const playClock = (p: { period: number; clockSec: number }) => `${periodLabel(p.period)} ${formatClock(p.clockSec)}`;

const th = 'px-1 py-1 font-semibold text-slate-400 text-right whitespace-nowrap';
const td = 'px-1 py-0.5 text-right tabular-nums whitespace-nowrap';
// The name column stays put while the stats scroll sideways on a narrow screen.
const sticky = 'sticky left-0 z-10 bg-surface-raised';
const tdName = `px-1.5 py-0.5 text-left whitespace-nowrap ${sticky}`;
const thName = `${th} text-left ${sticky}`;

/** The game clock now, in game seconds. */
function nowGameSec(live: LiveGame): number {
  if (live.state === 'post') return periodEndGameSec(Math.max(4, live.period));
  return gameSecondsAt(Math.max(1, live.period), live.clockSec);
}

function WholeGameCurve({ plays, margin, sigma, ctx, label }: { plays: LivePlay[]; margin: number | null; sigma: number | null; ctx: PossessionContext | null; label: string }) {
  const pts = useMemo(() => {
    const sorted = [...plays].sort((a, b) => a.order - b.order);
    const series = playWps(sorted, margin, sigma, ctx);
    // No figure from the shared model: no curve (nothing is filled in).
    if (!series) return [];
    return sorted.map((p, i) => ({ x: gameSecondsAt(p.period, p.clockSec), y: series.wps[i] }));
  }, [plays, margin, sigma, ctx]);
  if (pts.length < 2) return null;
  const maxX = Math.max(REGULATION_GAME_SEC, ...pts.map((p) => p.x));
  const W = 600;
  const H = 120;
  const d = pts.map((p, i) => `${i === 0 ? 'M' : 'L'}${((p.x / maxX) * W).toFixed(1)},${((1 - p.y) * H).toFixed(1)}`).join(' ');
  return (
    <svg viewBox={`0 0 ${W} ${H}`} className="w-full h-32" role="img" aria-label={label}>
      {[1, 2, 3].map((q) => (
        <line key={q} x1={(q * 720 * W) / maxX} x2={(q * 720 * W) / maxX} y1={0} y2={H} stroke="currentColor" className="text-slate-800" />
      ))}
      <line x1={0} x2={W} y1={H / 2} y2={H / 2} stroke="currentColor" className="text-slate-700" strokeDasharray="3 3" />
      <path d={d} fill="none" stroke="currentColor" className="text-orange-400" strokeWidth={1.5} />
    </svg>
  );
}

function FlowTab({ plays, margin, sigma, ctx, homeAbbr }: { plays: LivePlay[]; margin: number | null; sigma: number | null; ctx: PossessionContext | null; homeAbbr: string }) {
  const recent = plays.filter((p) => p.type !== 'Substitution').slice(-12).reverse();
  const hasWp = margin != null && sigma != null;
  return (
    <div className="space-y-2">
      {hasWp && (
        <div className="text-[11px] text-slate-500 font-mono flex flex-wrap items-center gap-x-2">
          <span>{homeAbbr} win probability, whole game (above the line favors {homeAbbr})</span>
          <LiveWpMethodLink testId="live-detail-wp-method" />
        </div>
      )}
      <WholeGameCurve plays={plays} margin={margin} sigma={sigma} ctx={ctx} label={`${homeAbbr} win probability over the whole game`} />
      <ul className="text-xs text-slate-300 space-y-0.5">
        {recent.map((p) => (
          <li key={p.seq} className="font-mono">
            <span className="text-slate-500">{playClock(p)}</span> {p.text}{' '}
            <span className="text-slate-500">
              ({p.awayScore}-{p.homeScore})
            </span>
          </li>
        ))}
      </ul>
    </div>
  );
}

function BoxTable({ team, onCourt }: { team: BoxTeam; onCourt: Set<string> }) {
  const played = team.players.filter((p) => !p.dnp);
  const dnp = team.players.filter((p) => p.dnp);
  const t = teamTotals(team);
  const row = (p: BoxPlayer) => (
    <tr key={p.id} className="border-t border-slate-800/60">
      <td className={tdName}>
        <span
          className={`inline-block w-1.5 h-1.5 rounded-full mr-1.5 ${onCourt.has(p.id) ? 'bg-emerald-400' : 'bg-transparent'}`}
          aria-label={onCourt.has(p.id) ? 'on the floor' : undefined}
        />
        <PlayerName id={p.id} name={p.name} className={p.starter ? 'text-white' : 'text-slate-300'} />
        <span className="text-slate-500 ml-1">{p.position}</span>
      </td>
      <td className={td}>{p.min}</td>
      <td className={`${td} text-white font-semibold`}>{p.pts}</td>
      <td className={td}>
        {p.fgm}-{p.fga}
      </td>
      <td className={td}>
        {p.tpm}-{p.tpa}
      </td>
      <td className={td}>
        {p.ftm}-{p.fta}
      </td>
      <td className={td}>{p.oreb}</td>
      <td className={td}>{p.reb}</td>
      <td className={td}>{p.ast}</td>
      <td className={td}>{p.stl}</td>
      <td className={td}>{p.blk}</td>
      <td className={td}>{p.tov}</td>
      <td className={td}>{p.pf}</td>
      <td className={td}>{signedInt(p.pm)}</td>
    </tr>
  );
  return (
    <div className="space-y-1 min-w-0">
      <div className="text-sm font-bold text-white">{team.abbr}</div>
      <div className="overflow-x-auto">
        <table className="w-full text-xs font-mono text-slate-300" data-testid={`box-${team.abbr}`}>
          <thead>
            <tr>
              <th className={thName}>Player</th>
              {['MIN', 'PTS', 'FG', '3P', 'FT', 'OREB', 'REB', 'AST', 'STL', 'BLK', 'TO', 'PF', '+/-'].map((h) => (
                <th key={h} className={th}>
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {played.map(row)}
            <tr className="border-t border-slate-600 text-white">
              <td className={tdName}>Team</td>
              <td className={td}>{t.min}</td>
              <td className={`${td} font-semibold`}>{t.pts}</td>
              <td className={td}>
                {t.fgm}-{t.fga}
              </td>
              <td className={td}>
                {t.tpm}-{t.tpa}
              </td>
              <td className={td}>
                {t.ftm}-{t.fta}
              </td>
              <td className={td}>{t.oreb}</td>
              <td className={td}>{t.reb}</td>
              <td className={td}>{t.ast}</td>
              <td className={td}>{t.stl}</td>
              <td className={td}>{t.blk}</td>
              <td className={td}>{t.tov}</td>
              <td className={td}>{t.pf}</td>
              <td className={td} />
            </tr>
          </tbody>
        </table>
      </div>
      {dnp.length > 0 && <div className="text-[11px] text-slate-500">Did not play: {dnp.map((p) => p.name).join(', ')}</div>}
    </div>
  );
}

export function AdvancedTab({ teams, gameSec }: { teams: BoxTeam[]; gameSec: number }) {
  const ratings = advancedTeams({ teams }, gameSec);
  return (
    <div className="space-y-4">
      <div className="overflow-x-auto">
        <table className="w-full text-xs font-mono text-slate-300" data-testid="advanced-teams">
          <thead>
            <tr>
              <th className={thName}>Team</th>
              {['Pace', 'ORtg', 'DRtg', 'Net', 'eFG%', 'TS%', 'TOV%', 'ORB%', 'FT rate'].map((h) => (
                <th key={h} className={th}>
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {ratings.map((r) => (
              <tr key={r.teamId} className="border-t border-slate-800/60">
                <td className={`${tdName} text-white font-bold`}>{r.abbr}</td>
                <td className={td}>{fix1(r.pace)}</td>
                <td className={td}>{fix1(r.ortg)}</td>
                <td className={td}>{fix1(r.drtg)}</td>
                <td className={td}>{r.ortg != null && r.drtg != null ? fix1(r.ortg - r.drtg) : '–'}</td>
                <td className={td}>{pct1(r.efg)}</td>
                <td className={td}>{pct1(r.ts)}</td>
                <td className={td}>{pct1(r.tovPct)}</td>
                <td className={td}>{pct1(r.orbPct)}</td>
                <td className={td}>{r.ftRate == null ? '–' : r.ftRate.toFixed(3)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        {teams.map((team) => (
          <div key={team.teamId} className="space-y-1 min-w-0">
            <div className="text-sm font-bold text-white">{team.abbr}</div>
            <div className="overflow-x-auto">
              <table className="w-full text-xs font-mono text-slate-300" data-testid={`advanced-${team.abbr}`}>
                <thead>
                  <tr>
                    <th className={thName}>Player</th>
                    {['MIN', 'TS%', 'eFG%', 'USG%', 'AST/TO', 'GmSc'].map((h) => (
                      <th key={h} className={th}>
                        {h}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {advancedPlayers(team).map((p) => (
                    <tr key={p.id} className="border-t border-slate-800/60">
                      <td className={tdName}><PlayerName id={p.id} name={p.name} /></td>
                      <td className={td}>{p.min}</td>
                      <td className={td}>{pct1(p.ts)}</td>
                      <td className={td}>{pct1(p.efg)}</td>
                      <td className={td}>{pct1(p.usg)}</td>
                      <td className={td}>{fix1(p.astTo)}</td>
                      <td className={`${td} text-white`}>{p.gmsc.toFixed(1)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        ))}
      </div>
      <p className="text-[11px] text-slate-500 max-w-3xl">
        Possessions are estimated as FGA − OREB + TOV + 0.44 × FTA (average of both teams). Ratings are points per 100 possessions; pace is
        possessions per 48 minutes. USG% is the share of team possessions a player used while on the floor. GmSc is Hollinger&apos;s Game Score.
      </p>
    </div>
  );
}

const KIND_LABEL: Record<PlayKind, string> = {
  three: '3PT',
  two: '2PT',
  free_throw: 'FT',
  steal: 'Steal',
  block: 'Block',
  turnover: 'Turnover',
  offensive_rebound: 'Off. reb',
  defensive_rebound: 'Def. reb',
  other: 'Play',
};

function MomentsTab({ plays, margin, sigma, ctx, homeAbbr, awayAbbr }: { plays: LivePlay[]; margin: number | null; sigma: number | null; ctx: PossessionContext | null; homeAbbr: string; awayAbbr: string }) {
  const { km, noWp } = useMemo(() => {
    const sorted = [...plays].sort((a, b) => a.order - b.order);
    const series = playWps(sorted, margin, sigma, ctx);
    return series
      ? { km: keyMomentsFromWps(sorted, series, SWING_COUNT, ctx), noWp: false }
      : { km: keyMomentsWithoutWp(sorted, SWING_COUNT), noWp: true };
  }, [plays, margin, sigma, ctx]);
  return <KeyMomentsView km={km} possessionAware={ctx != null} homeAbbr={homeAbbr} awayAbbr={awayAbbr} noWp={noWp} />;
}

/**
 * Key moments display. `final` is a finished game (a past-game replay): no "current" run
 * or drought. `noWp`: the game has no win probability, so there are no swings to list.
 */
export function KeyMomentsView({
  km,
  possessionAware,
  homeAbbr,
  awayAbbr,
  final = false,
  noWp = false,
}: {
  km: KeyMoments;
  possessionAware: boolean;
  homeAbbr: string;
  awayAbbr: string;
  final?: boolean;
  noWp?: boolean;
}) {
  const ctx = possessionAware;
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
        {!final && km.currentRun && <span className="px-2 py-0.5 rounded-full bg-orange-500/10 text-orange-300 border border-orange-500/30">Current run: {runText(km.currentRun)}</span>}
        {km.biggestRun && <span className={chip}>Biggest run: {runText(km.biggestRun)}</span>}
        {(['away', 'home'] as const).map((s) =>
          !final && km.drought[s] != null ? (
            <span key={`d-${s}`} className="px-2 py-0.5 rounded-full bg-sky-500/10 text-sky-300 border border-sky-500/30">
              {abbr(s)}: no field goal for {formatClock(km.drought[s]!)}
            </span>
          ) : null,
        )}
      </div>
      <div>
        <div className="text-[11px] text-slate-500 font-mono mb-1">Biggest win probability swings</div>
        {noWp ? (
          <div className="text-xs text-slate-400">No win probability was stored for this game.</div>
        ) : km.swings.length === 0 ? (
          <div className="text-xs text-slate-400">No scoring yet.</div>
        ) : (
          <ol className="text-xs text-slate-300 space-y-1" data-testid="key-swings">
            {km.swings.map((s) => {
              const toward = s.delta >= 0 ? homeAbbr : awayAbbr;
              return (
                <li key={s.seq} className="font-mono">
                  <span className="inline-block min-w-[4.5rem] text-slate-500">[{KIND_LABEL[s.kind]}]</span>{' '}
                  <span className={s.delta >= 0 ? 'text-orange-300' : 'text-slate-200'}>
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
        {ctx && (
          <p className="text-[11px] text-slate-500 mt-1">
            The win probability here counts who has the ball, so steals, blocks, turnovers and rebounds move it too. At most two of the swings are
            3-pointers.
          </p>
        )}
      </div>
      {ctx && (
        <div>
          <div className="text-[11px] text-slate-500 font-mono mb-1">Defensive plays that led to points</div>
          {km.defensive.length === 0 ? (
            <div className="text-xs text-slate-400">{final ? 'No steal or block turned into points.' : 'No steal or block has turned into points yet.'}</div>
          ) : (
            <ol className="text-xs text-slate-300 space-y-1" data-testid="key-defensive">
              {km.defensive.map((d) => (
                <li key={d.seq} className="font-mono">
                  <span className="text-emerald-300">
                    {abbr(d.side)} {d.kind === 'steal' ? 'steal' : 'block'}
                    {d.player ? ` by ${d.player}` : ''}
                  </span>{' '}
                  <span className="text-slate-500">{playClock(d)}</span>, {d.points} point{d.points === 1 ? '' : 's'} on the possession,{' '}
                  {d.gain >= 0 ? '+' : '−'}
                  {Math.abs(d.gain * 100).toFixed(1)}% win probability for {abbr(d.side)}
                </li>
              ))}
            </ol>
          )}
        </div>
      )}
    </div>
  );
}

/** "Q2 7:30" for a game-seconds mark (a period's end reads as that period at 0:00). */
function gameTimeLabel(sec: number): string {
  let p = 1;
  while (sec > periodEndGameSec(p)) p++;
  return `${periodLabel(p)} ${formatClock(periodEndGameSec(p) - sec)}`;
}

const signed = (n: number) => (n > 0 ? `+${n}` : `${n}`);

/** Heat fill for a plus-minus: green when the team outscored, red when outscored, faint when even; depth scales with |pm| / scale. */
function heatStyle(pm: number, scale: number): React.CSSProperties {
  const depth = Math.min(1, Math.abs(pm) / scale);
  if (pm === 0) return { fill: 'rgb(100 116 139)', fillOpacity: 0.35 };
  return { fill: pm > 0 ? 'rgb(52 211 153)' : 'rgb(251 113 133)', fillOpacity: 0.3 + 0.7 * depth };
}

export function RotationTab({ rotation, nowSec, period, final = false }: { rotation: TeamRotation[]; nowSec: number; period: number; final?: boolean }) {
  const [mode, setMode] = useState<'pm' | 'role'>('pm');
  const lastPeriod = Math.max(4, period);
  const maxX = periodEndGameSec(lastPeriod);
  const scale = maxAbsPlusMinus(rotation);
  const W = 600;
  const ROW = 14;
  const LABEL = 120;
  const x = (sec: number) => LABEL + (sec / maxX) * W;
  const names = new Map(rotation.flatMap((t) => t.players.map((p) => [p.id, p.name] as const)));
  const lastName = (id: string) => (names.get(id) ?? id).split(' ').slice(-1)[0];
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-3 text-[11px] text-slate-400">
        <span>Color:</span>
        {(['pm', 'role'] as const).map((m) => (
          <button
            key={m}
            type="button"
            aria-pressed={mode === m}
            onClick={() => setMode(m)}
            className={`px-2 py-0.5 rounded border ${mode === m ? 'border-slate-400 text-white' : 'border-slate-700 text-slate-400'}`}
          >
            {m === 'pm' ? '+/- heat' : 'Starter / bench'}
          </button>
        ))}
        {mode === 'pm' && (
          <span className="flex items-center gap-1" data-testid="rotation-heat-legend">
            <span className="inline-block w-3 h-2 rounded-sm" style={{ background: 'rgb(251 113 133)' }} />
            {`${signed(-scale)}`}
            <span className="inline-block w-3 h-2 rounded-sm ml-1" style={{ background: 'rgb(100 116 139)', opacity: 0.35 }} />
            0
            <span className="inline-block w-3 h-2 rounded-sm ml-1" style={{ background: 'rgb(52 211 153)' }} />
            {signed(scale)}
          </span>
        )}
      </div>
      {rotation.map((team) => {
        const top = mode === 'pm' ? ROW + 4 : 0; // the lineup strip sits above the player rows
        const H = top + team.players.length * ROW;
        return (
          <div key={team.teamId}>
            <div className="text-sm font-bold text-white mb-1">{team.abbr}</div>
            <svg viewBox={`0 0 ${LABEL + W} ${H + 14}`} className="w-full" role="img" aria-label={`${team.abbr} rotation`} data-testid={`rotation-${team.abbr}`}>
              {Array.from({ length: lastPeriod }, (_, i) => i + 1).map((p) => (
                <g key={p}>
                  <line x1={x(periodStartGameSec(p))} x2={x(periodStartGameSec(p))} y1={0} y2={H} stroke="currentColor" className="text-slate-800" />
                  <text x={x(periodStartGameSec(p)) + 3} y={H + 11} className="fill-slate-500" fontSize={9} fontFamily="monospace">
                    {periodLabel(p)}
                  </text>
                </g>
              ))}
              {mode === 'pm' && (
                <g data-testid={`stretches-${team.abbr}`}>
                  <text x={0} y={10} fontSize={10} fontFamily="monospace" className="fill-slate-400">
                    Lineup +/-
                  </text>
                  {team.stretches.map((s, j) => (
                    <rect key={j} x={x(s.start)} y={2} width={Math.max(1, x(s.end) - x(s.start))} height={ROW - 2} style={heatStyle(s.plusMinus, scale)} data-pm={s.plusMinus} data-stretch="">
                      <title>{`${team.abbr} ${signed(s.plusMinus)}, ${gameTimeLabel(s.start)} to ${gameTimeLabel(s.end)}: ${s.lineup.map(lastName).join(', ')}`}</title>
                    </rect>
                  ))}
                </g>
              )}
              {team.players.map((p, i) => (
                <g key={p.id}>
                  <text x={0} y={top + i * ROW + 10} fontSize={10} fontFamily="monospace" className={p.onCourt ? 'fill-emerald-300' : 'fill-slate-300'}>
                    {p.name.length > 18 ? `${p.name.slice(0, 17)}…` : p.name}
                  </text>
                  {p.stints.map((s, j) => (
                    <rect
                      key={j}
                      x={x(s.start)}
                      y={top + i * ROW + 2}
                      width={Math.max(1, ((s.end - s.start) / maxX) * W)}
                      height={ROW - 4}
                      rx={2}
                      className={mode === 'role' ? (p.starter ? 'fill-orange-400/80' : 'fill-slate-400/70') : undefined}
                      style={mode === 'pm' ? heatStyle(s.plusMinus, scale) : undefined}
                      data-pm={s.plusMinus}
                    >
                      <title>{`${p.name}: ${gameTimeLabel(s.start)} to ${gameTimeLabel(s.end)}, ${team.abbr} ${signed(s.plusMinus)}`}</title>
                    </rect>
                  ))}
                </g>
              ))}
              <line x1={x(nowSec)} x2={x(nowSec)} y1={0} y2={H} stroke="currentColor" className="text-rose-400" strokeDasharray="2 2" />
            </svg>
          </div>
        );
      })}
      <p className="text-[11px] text-slate-500 max-w-3xl">
        Built from substitution plays. The play-by-play does not list who starts each quarter, so those lineups are inferred from who
        appears first in the quarter; a quarter-start change can show up a few plays late.{' '}
        {final ? 'Green names finished the game on the floor.' : 'Green names are on the floor now.'} In +/- heat,
        each bar is the team&apos;s scoring margin while that player (or, on the top strip, that five) was on the floor: green when the
        team outscored the other side, red when outscored, deeper for bigger margins, scaled to the largest stretch in this game. Hover a
        bar for the margin and the five on the floor.
      </p>
    </div>
  );
}

export function HotColdTab({ teams, season, final = false }: { teams: BoxTeam[]; season: Readonly<Record<string, SeasonLine>>; final?: boolean }) {
  const pill = { hot: 'bg-rose-500/10 text-rose-300 border-rose-500/30', cold: 'bg-sky-500/10 text-sky-300 border-sky-500/30', normal: '', no_data: '' };
  const label = { hot: 'Hot', cold: 'Cold', normal: '', no_data: 'no season data' };
  return (
    <div className="space-y-4">
      <div className="grid gap-4 lg:grid-cols-2">
        {teams.map((team) => (
          <div key={team.teamId} className="space-y-1 min-w-0">
            <div className="text-sm font-bold text-white">{team.abbr}</div>
            <div className="overflow-x-auto">
              <table className="w-full text-xs font-mono text-slate-300" data-testid={`hotcold-${team.abbr}`}>
                <thead>
                  <tr>
                    <th className={thName}>Player</th>
                    {['MIN', 'PTS', 'Exp.', 'Diff', 'TS%', 'Season', '3P%', 'Season'].map((h, i) => (
                      <th key={i} className={th}>
                        {h}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {hotCold(team.players, season).map((r) => (
                    <tr key={r.id} className="border-t border-slate-800/60">
                      <td className={tdName}>
                        <PlayerName id={r.id} name={r.name} />
                        {label[r.status] && (
                          <span className={`ml-1.5 px-1.5 rounded-full border text-[10px] ${pill[r.status] || 'border-slate-700 text-slate-500'}`}>{label[r.status]}</span>
                        )}
                      </td>
                      <td className={td}>{r.min}</td>
                      <td className={`${td} text-white`}>{r.pts}</td>
                      <td className={td}>{fix1(r.expected)}</td>
                      <td className={td}>{r.delta == null ? '–' : r.delta > 0 ? `+${r.delta.toFixed(1)}` : r.delta.toFixed(1)}</td>
                      <td className={td}>{pct1(r.tsTonight)}</td>
                      <td className={`${td} text-slate-500`}>{pct1(r.tsSeason)}</td>
                      <td className={td}>{r.tpa > 0 ? pct1(r.tpTonight) : '–'}</td>
                      <td className={`${td} text-slate-500`}>{pct1(r.tpSeason)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        ))}
      </div>
      <p className="text-[11px] text-slate-500 max-w-3xl">
        Expected points are the player&apos;s season points per minute times {final ? 'this game’s' : 'tonight’s'} minutes. Hot: 8+ minutes and
        at least max(4, 35%) above expected. Cold: 12+ minutes and that far below. Season numbers come from this site&apos;s player data as of the
        last refresh{final ? ', so they can include this game' : ''}.
      </p>
    </div>
  );
}

export function GameDetail({ gameId, live, homeAbbr, awayAbbr, margin, sigma, possession, playerValues, season }: GameDetailProps) {
  const [tab, setTab] = useState<DetailTab>('flow');
  const summary = useLiveSummary(live.eventId, live.state);
  const ctx = useMemo<PossessionContext | null>(
    () => (possession ? { params: possession, homeId: live.home.espnId, awayId: live.away.espnId } : null),
    [possession, live.home.espnId, live.away.espnId],
  );
  const injuryAdj = useMemo(
    () => computeInjuryAdjustment(summary.injuries, playerValues, live.home.espnId, live.away.espnId),
    [summary.injuries, playerValues, live.home.espnId, live.away.espnId],
  );
  // The shared model's injury term, folded into the margin (margin + injuryAdj, as liveHomeWp does).
  const effectiveMargin = margin == null ? null : margin + injuryAdj.netHomeAdj;
  const excitement = useMemo(() => {
    if (summary.plays.length < 2) return null;
    const sorted = [...summary.plays].sort((a, b) => a.order - b.order);
    const series = playWps(sorted, effectiveMargin, sigma, ctx);
    if (!series) return null;
    return computeExcitementIndex(series.wps.map((y) => ({ y })));
  }, [summary.plays, effectiveMargin, sigma, ctx]);
  const nowSec = nowGameSec(live);
  // Away team first, matching the "AWAY @ HOME" order used on the cards.
  const teams = useMemo(() => {
    const t = summary.box?.teams ?? [];
    return [...t].sort((a, b) => Number(a.teamId === live.home.espnId) - Number(b.teamId === live.home.espnId));
  }, [summary.box, live.home.espnId]);
  const rotation = useMemo(() => (summary.box ? buildRotation(summary.plays, { teams }, nowSec, live.home.espnId) : []), [summary.box, summary.plays, teams, nowSec, live.home.espnId]);
  const onCourt = useMemo(() => onCourtNow(rotation), [rotation]);
  const needsBox = tab === 'box' || tab === 'advanced' || tab === 'rotation' || tab === 'hotcold';

  return (
    <section className="bg-surface-raised border border-slate-800 rounded-xl p-4 space-y-3" data-testid={`live-detail-${gameId}`} aria-label={`${awayAbbr} at ${homeAbbr} game detail`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="font-mono text-white text-sm">
          <span className="font-bold">{awayAbbr}</span> {live.away.score} <span className="text-slate-500">@</span> <span className="font-bold">{homeAbbr}</span> {live.home.score}{' '}
          <span className="text-xs text-slate-400">{live.detail}</span>
        </div>
        <div className="flex flex-wrap items-center gap-1.5 text-[11px] font-mono">
          {excitement && (
            <span
              data-testid="live-detail-excitement"
              className="px-2 py-0.5 rounded-full bg-indigo-500/10 text-indigo-300 border border-indigo-500/30"
            >
              Excitement {excitement.score.toFixed(1)}/10 · {excitement.tier}
            </span>
          )}
          {injuryAdj.playersOut.length > 0 && (
            <span
              data-testid="live-detail-injury-adj"
              className="px-2 py-0.5 rounded-full bg-amber-500/10 text-amber-300 border border-amber-500/30"
              title={injuryAdj.playersOut.map((p) => `${p.name} (-${p.impactPts.toFixed(1)} pts)`).join(', ')}
            >
              Injury adj: {injuryAdj.netHomeAdj >= 0 ? '+' : ''}
              {injuryAdj.netHomeAdj.toFixed(1)} {homeAbbr} ({injuryAdj.playersOut.length} out)
            </span>
          )}
        </div>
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
            className={`px-3 py-1.5 text-xs font-mono -mb-px border-b-2 ${tab === t.id ? 'border-orange-400 text-white' : 'border-transparent text-slate-400 hover:text-slate-200'}`}
          >
            {t.label}
          </button>
        ))}
      </div>
      <div role="tabpanel" id={`panel-${gameId}`} aria-labelledby={`tab-${gameId}-${tab}`}>
        {summary.status === 'unavailable' && <div className="text-xs text-slate-400 mb-2">Play-by-play unavailable right now; retrying.</div>}
        {summary.status === 'loading' && <div className="text-xs text-slate-400">Loading play-by-play…</div>}
        {summary.status !== 'loading' && needsBox && teams.length !== 2 && <div className="text-xs text-slate-400">Box score not available yet.</div>}
        {tab === 'flow' && <FlowTab plays={summary.plays} margin={effectiveMargin} sigma={sigma} ctx={ctx} homeAbbr={homeAbbr} />}
        {tab === 'box' && teams.length === 2 && (
          <div className="grid gap-4 xl:grid-cols-2">
            {teams.map((t) => (
              <BoxTable key={t.teamId} team={t} onCourt={onCourt[t.teamId] ?? new Set()} />
            ))}
          </div>
        )}
        {tab === 'advanced' && teams.length === 2 && <AdvancedTab teams={teams} gameSec={nowSec} />}
        {tab === 'moments' && <MomentsTab plays={summary.plays} margin={effectiveMargin} sigma={sigma} ctx={ctx} homeAbbr={homeAbbr} awayAbbr={awayAbbr} />}
        {tab === 'rotation' && teams.length === 2 && <RotationTab rotation={rotation} nowSec={nowSec} period={live.period} />}
        {tab === 'hotcold' && teams.length === 2 && <HotColdTab teams={teams} season={season} />}
      </div>
    </section>
  );
}
