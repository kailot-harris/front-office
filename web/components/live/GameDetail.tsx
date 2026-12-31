'use client';

/**
 * Live view of one game, with six tabs: game flow, box score, team stats, drives,
 * key moments, and hot & cold. On /matchups it renders inside the shared detail panel
 * (variant "panel", front-office#283): one column, the tab row and wide tables scroll
 * sideways. Team names link to the team pages (front-office#286).
 * Everything is read or computed in the browser from the ESPN summary
 * (drives, plays, box score); nothing is stored.
 */
import React, { useEffect, useMemo, useState } from 'react';
import type { BoxTeam, LiveDrive, LiveGame, LivePlay, TeamStatLine } from '@/lib/live/espnAdapter';
import { TEAM_STATS } from '@/lib/live/espnAdapter';
import { liveHomeWp } from '@/components/fo-shared/live/wp/nflLiveWp';
import { formatClock, gameSecondsAt, periodEndGameSec, periodLabel, periodStartGameSec, REGULATION_GAME_SEC, REGULATION_PERIODS } from '@/lib/live/liveClock';
import { driveHeat, type DriveHeat, type DriveHeatPoint } from '@/lib/live/driveHeat';
import { keyMoments, type MomentsContext, type PlayKind, type Run } from '@/lib/live/keyMoments';
import { playHomeWps } from '@/lib/live/playWp';
import { hidesLiveNumber, NEUTRAL_SITE_LABEL, PLAYOFF_OT_TEXT, PLAYOFF_REG_NOTE, type PlayoffInfo } from '@/lib/live/playoffGames';
import type { LiveWpModel, LiveWpState } from '@/components/fo-shared/live/wp/nflSituationWp';
import { useLiveSummary } from './useLiveFeed';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { detectQbChange, type LiveQbRosters, type QbChangeState } from '@/lib/live/qbChange';
import { COLD_MIN_TOUCHES, GAME_SHARE_FLOOR, gameLinesFromBox, gameShare, HOT_MIN_TOUCHES, hotCold, MARGIN_SHARE, MARGIN_YARDS, type SeasonLine } from '@/lib/live/hotCold';

export const DETAIL_TABS = [
  { id: 'flow', label: 'Game flow' },
  { id: 'box', label: 'Box score' },
  { id: 'team', label: 'Team stats' },
  { id: 'drives', label: 'Drives' },
  { id: 'moments', label: 'Key moments' },
  { id: 'hotcold', label: 'Hot & cold' },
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
  /** The card's live number comes from the situation-aware model. */
  situationModel?: boolean;
  /** The situation-aware model (live_wp_model.json); when shipped, the whole-game curve and key moments use it per play. */
  wpModel?: LiveWpModel | null;
  /** live_season_lines.json, keyed by ESPN athlete id; without it the Hot & cold tab says so (NFL_analytics#307). */
  seasonLines?: Readonly<Record<string, SeasonLine>> | null;
  /** Called with which teams have an active QB change, so the card's live number can apply the fitted shift. */
  onQbChange?: (flags: { home: boolean; away: boolean }) => void;
  /** "panel": inside the shared detail panel (no card chrome, tab row scrolls sideways). Default "card". */
  variant?: 'card' | 'panel';
  /** Set for a playoff game: names the round, adds the note, and shows no probability in overtime (NFL_analytics#516). */
  playoff?: PlayoffInfo;
}

const playClock = (p: { period: number; clockSec: number }) => `${periodLabel(p.period)} ${formatClock(p.clockSec)}`;

const th = 'px-1 py-1 font-semibold text-slate-400 text-right whitespace-nowrap';
const td = 'px-1 py-0.5 text-right tabular-nums whitespace-nowrap';
// The name column stays put while the stats scroll sideways on a narrow screen.
const sticky = 'sticky left-0 z-10 bg-surface-raised';
const tdName = `px-1.5 py-0.5 text-left whitespace-nowrap ${sticky}`;
const thName = `${th} text-left ${sticky}`;

function WholeGameCurve({ plays, margin, sigma, label, situation, hideOvertime }: { plays: LivePlay[]; margin: number; sigma: number; label: string; situation: MomentsContext | null; hideOvertime: boolean }) {
  const wps = useMemo(() => (situation ? playHomeWps(plays, { ...situation, margin, sigma, hideOvertime }) : null), [plays, margin, sigma, situation, hideOvertime]);
  // playHomeWps is aligned to plays sorted by feed order; the summary's plays already are.
  const sorted = wps ? [...plays].sort((a, b) => a.order - b.order) : plays;
  const pts = sorted.map((p, i) => ({
    x: gameSecondsAt(p.period, p.clockSec),
    y: wps ? wps[i] : hideOvertime && p.period > REGULATION_PERIODS ? null : liveHomeWp({ state: 'in', lead: p.homeScore - p.awayScore, period: p.period, clockSec: p.clockSec, margin, sigma }),
  }));
  // A play with no probability (an input missing) is a gap in the line, never a guessed point.
  if (pts.filter((p) => p.y != null).length < 2) return null;
  const maxX = Math.max(REGULATION_GAME_SEC, ...pts.map((p) => p.x));
  const W = 600;
  const H = 120;
  const d = pts
    .map((p, i) => (p.y == null ? '' : `${i === 0 || pts[i - 1].y == null ? 'M' : 'L'}${((p.x / maxX) * W).toFixed(1)},${((1 - p.y) * H).toFixed(1)}`))
    .filter(Boolean)
    .join(' ');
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

function FlowTab({
  plays, margin, sigma, homeAbbr, situationModel, situation, hideOvertime,
}: { plays: LivePlay[]; margin: number; sigma: number; homeAbbr: string; situationModel: boolean; situation: MomentsContext | null; hideOvertime: boolean }) {
  const recent = plays.filter((p) => !NOISE.has(p.type)).slice(-12).reverse();
  return (
    <div className="space-y-2">
      <div className="text-[11px] text-slate-500 font-mono">{homeAbbr} win probability, whole game (above the line favors {homeAbbr})</div>
      <WholeGameCurve plays={plays} margin={margin} sigma={sigma} situation={situation} hideOvertime={hideOvertime} label={`${homeAbbr} win probability over the whole game`} />
      {situation ? (
        <div className="text-[11px] text-slate-500 font-mono" data-testid="flow-curve-note">
          This curve uses down, distance, field position and possession at each snap as well as the score and the time left. Timeouts are not in the
          play-by-play, so its last point can differ a little from the live number on the card.
        </div>
      ) : situationModel && (
        <div className="text-[11px] text-slate-500 font-mono" data-testid="flow-curve-note">
          This curve uses the score and the time left only; the live number on the card also uses down, distance, field position and possession at each snap (the same numbers as the Game flow curve).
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

function BoxTeamTables({ team, season }: { team: BoxTeam; season?: Readonly<Record<string, SeasonLine>> | null }) {
  const cats = team.categories.filter((c) => c.rows.length > 0);
  return (
    <div className="space-y-3 min-w-0" data-testid={`box-${team.abbr}`}>
      <div className="text-sm font-bold text-white">
        <TeamLink team={team.abbr}>{team.abbr}</TeamLink>
      </div>
      {cats.length === 0 && <div className="text-xs text-slate-400">No stats yet.</div>}
      {cats.map((c) => (
        <div key={c.name} className="overflow-x-auto" tabIndex={0} role="region" aria-label={`${team.abbr} ${c.label}`}>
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
                  <td className={tdName}>
                    {/* Box rows carry ESPN ids; the season export maps them to the panel's GSIS id. */}
                    <PlayerName id={season?.[r.id]?.gsisId} name={r.name} className="inline-flex items-center min-h-6" />
                  </td>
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
    <div className="overflow-x-auto" tabIndex={0} role="region" aria-label="Team stats">
      <table className="w-full max-w-xl text-xs font-mono text-slate-300" data-testid="team-stats">
        <thead>
          <tr>
            <th className={thName}>Stat</th>
            {ordered.map((l) => (
              <th key={l.teamId} className={th}>
                <TeamLink team={l.abbr}>{l.abbr}</TeamLink>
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

const HEAT_GAIN = 'rgb(52 211 153)';
const HEAT_LOSS = 'rgb(251 113 133)';
const HEAT_EVEN = 'rgb(100 116 139)';
const heatDepth = (swing: number, scale: number) => (scale > 0 ? Math.min(1, Math.abs(swing) / scale) : 0);
const heatColor = (swing: number) => (swing > 0 ? HEAT_GAIN : swing < 0 ? HEAT_LOSS : HEAT_EVEN);

/** Bar fill for a drive's swing: green when the offense gained win probability, red when it lost, depth scaled to the game's largest swing. */
function driveBarStyle(swing: number | null, scale: number): React.CSSProperties {
  if (swing == null || swing === 0) return { fill: HEAT_EVEN, fillOpacity: 0.35 };
  return { fill: heatColor(swing), fillOpacity: 0.3 + 0.7 * heatDepth(swing, scale) };
}

/** Row tint for the drives table: same colours as the strip, kept light so the text stays readable. */
function driveRowStyle(swing: number | null, scale: number): React.CSSProperties | undefined {
  if (swing == null || swing === 0) return undefined;
  const alpha = 0.06 + 0.24 * heatDepth(swing, scale);
  return { backgroundColor: heatColor(swing).replace(')', ` / ${alpha.toFixed(3)})`) };
}

/** "+12%" style win probability change, rounded to a whole point. */
export const formatSwing = (swing: number) => {
  const pts = Math.round(swing * 100);
  return pts > 0 ? `+${pts}%` : `${pts}%`;
};

const pointLabel = (p: DriveHeatPoint) => `${periodLabel(p.period)} ${formatClock(p.clockSec)}`;

function DriveHeatStrip({
  drives, heat, scale, teams,
}: { drives: LiveDrive[]; heat: DriveHeat[]; scale: number; teams: { id: string; abbr: string }[] }) {
  const placed = heat.map((h, i) => ({ h, d: drives[i] })).filter((x) => x.h.start && x.h.end);
  if (placed.length === 0) return null;
  const lastPeriod = Math.max(REGULATION_PERIODS, ...placed.map((x) => x.h.end!.period));
  const maxX = periodEndGameSec(lastPeriod);
  const W = 600;
  const LABEL = 40;
  const ROW = 16;
  const H = teams.length * ROW;
  const x = (sec: number) => LABEL + (sec / maxX) * W;
  return (
    <svg viewBox={`0 0 ${LABEL + W} ${H + 14}`} className="w-full" role="img" aria-label="Drive heat by team across game time" data-testid="drive-heat-strip">
      {Array.from({ length: lastPeriod }, (_, i) => i + 1).map((p) => (
        <g key={p}>
          <line x1={x(periodStartGameSec(p))} x2={x(periodStartGameSec(p))} y1={0} y2={H} stroke="currentColor" className="text-slate-800" />
          <text x={x(periodStartGameSec(p)) + 3} y={H + 11} className="fill-slate-500" fontSize={9} fontFamily="monospace">
            {periodLabel(p)}
          </text>
        </g>
      ))}
      {teams.map((t, row) => (
        <g key={t.id} data-testid={`drive-heat-${t.abbr}`}>
          <text x={0} y={row * ROW + 11} fontSize={10} fontFamily="monospace" className="fill-slate-300">
            {t.abbr}
          </text>
          {placed
            .filter((p) => p.h.teamId === t.id)
            .map(({ h, d }) => {
              const x0 = x(h.start!.gameSec);
              const x1 = x(h.end!.gameSec);
              const what = d.inProgress ? 'In progress' : d.result || 'Drive';
              const swingText = h.swing == null ? 'WP change not available' : `WP ${formatSwing(h.swing)}`;
              return (
                <rect
                  key={h.driveId}
                  x={x0}
                  y={row * ROW + 2}
                  width={Math.max(2, x1 - x0)}
                  height={ROW - 4}
                  style={driveBarStyle(h.swing, scale)}
                  stroke={d.inProgress ? 'rgb(252 211 77)' : undefined}
                  strokeDasharray={d.inProgress ? '2 2' : undefined}
                  data-drive={h.driveId}
                  data-swing={h.swing ?? ''}
                  data-in-progress={d.inProgress ? '' : undefined}
                >
                  <title>{`${t.abbr} ${what}, ${pointLabel(h.start!)} to ${pointLabel(h.end!)}: ${swingText}`}</title>
                </rect>
              );
            })}
        </g>
      ))}
    </svg>
  );
}

export interface DrivesTabProps {
  drives: LiveDrive[];
  plays: LivePlay[];
  homeId: string;
  awayId: string;
  /** Home win probability after each play (plays in game order). Without it the table shows no heat. */
  homeWps?: readonly (number | null)[];
  /** Home win probability before the first play (the pregame number at a 0-0 score); null when not available. */
  kickoffHomeWp: number | null;
  /** What the series is built from, for the footnote. */
  wpBasis?: 'score-clock' | 'situation';
}

export function DrivesTab({ drives, plays, homeId, awayId, homeWps, kickoffHomeWp, wpBasis = 'score-clock' }: DrivesTabProps) {
  const result = useMemo(
    () => (homeWps ? driveHeat(drives, plays, homeWps, homeId, kickoffHomeWp) : null),
    [drives, plays, homeWps, homeId, kickoffHomeWp],
  );
  if (drives.length === 0) return <div className="text-xs text-slate-400">No drives yet.</div>;
  const heatById = new Map((result?.drives ?? []).map((h) => [h.driveId, h]));
  const scale = result?.maxAbsSwing ?? 0;
  const abbrOf = (id: string) => drives.find((d) => d.teamId === id)?.abbr || id;
  const teams = [awayId, homeId].map((id) => ({ id, abbr: abbrOf(id) }));
  const latest = [...drives].reverse();
  return (
    <div className="space-y-2">
      {result && (
        <div className="space-y-1">
          <div className="flex flex-wrap items-center gap-3 text-[11px] text-slate-400 font-mono">
            <span>Drive heat: win probability gained or lost by the team with the ball</span>
            <span className="flex items-center gap-1" data-testid="drive-heat-legend">
              <span className="inline-block w-3 h-2 rounded-sm" style={{ background: HEAT_LOSS }} />
              {formatSwing(-scale)}
              <span className="inline-block w-3 h-2 rounded-sm ml-1" style={{ background: HEAT_EVEN, opacity: 0.35 }} />
              0
              <span className="inline-block w-3 h-2 rounded-sm ml-1" style={{ background: HEAT_GAIN }} />
              {formatSwing(scale)}
            </span>
          </div>
          <DriveHeatStrip drives={drives} heat={result.drives} scale={scale} teams={teams} />
        </div>
      )}
      <div className="overflow-x-auto" tabIndex={0} role="region" aria-label="Drives">
        <table className="w-full text-xs font-mono text-slate-300" data-testid="drives">
          <thead>
            <tr>
              <th className={thName}>Team</th>
              {['Qtr', 'Start', 'From', 'Plays', 'Yds', 'Time', 'WP +/-', 'Result'].map((h) => (
                <th key={h} className={th}>
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {latest.map((d) => {
              const h = heatById.get(d.id);
              const swing = h?.swing ?? null;
              return (
                <tr
                  key={d.id}
                  className={`border-t border-slate-800/60 ${d.isScore ? 'text-emerald-300' : ''}`}
                  style={driveRowStyle(swing, scale)}
                  data-swing={swing ?? ''}
                >
                  <td className={`${tdName} font-bold`}>
                    {/* A 24px target: drive rows are dense, and axe's target-size rule (WCAG 2.5.8) needs the room. */}
                    <TeamLink team={d.abbr} className="inline-flex min-h-[24px] min-w-[24px] items-center">
                      {d.abbr}
                    </TeamLink>
                  </td>
                  <td className={td}>{d.period != null ? periodLabel(d.period) : '–'}</td>
                  <td className={td}>{d.startClock || '–'}</td>
                  <td className={td}>{d.startText || '–'}</td>
                  <td className={td}>{d.plays ?? '–'}</td>
                  <td className={td}>{d.yards ?? '–'}</td>
                  <td className={td}>{d.time || '–'}</td>
                  <td className={`${td} ${swing == null ? '' : swing > 0 ? 'text-emerald-300' : swing < 0 ? 'text-rose-300' : ''}`} data-testid="drive-swing">
                    {swing == null ? '–' : formatSwing(swing)}
                  </td>
                  <td className={`${td} text-left`}>{d.inProgress ? <span className="text-amber-300">In progress</span> : d.result || '–'}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
      {result && (
        <p className="text-[11px] text-slate-500 max-w-3xl" data-testid="drive-heat-note">
          Each drive is colored by how much win probability it moved toward the team with the ball, from just before its first play to just
          after its last: green gained, red lost, deeper color for bigger moves, scaled to this game&apos;s largest drive swing (
          {formatSwing(scale).replace('+', '')}). The drive still under way is outlined and its number is so far.{' '}
          {wpBasis === 'situation'
            ? 'Win probability here uses the score, the time left, down, distance, field position and possession at each snap (the same numbers as the Game flow curve).'
            : 'Win probability here uses the score and the time left only, so a drive shows a change mostly when it puts points on the board or runs clock.'}{' '}
          A drive whose plays are missing from the feed has no number.
        </p>
      )}
    </div>
  );
}

/** Short label for each kind of swing. */
export const KIND_LABEL: Record<PlayKind, string> = {
  td_pass: 'TD pass',
  td_run: 'TD run',
  return_td: 'Return TD',
  field_goal: 'Field goal',
  safety: 'Safety',
  interception: 'Interception',
  fumble_lost: 'Fumble lost',
  sack: 'Sack',
  fourth_down_stop: '4th-down stop',
  missed_kick: 'Missed/blocked kick',
  big_play: 'Big play',
  other: 'Play',
};

function MomentsTab({
  plays, margin, sigma, homeAbbr, awayAbbr, abbrById, situation, hideOvertime,
}: { plays: LivePlay[]; margin: number; sigma: number; homeAbbr: string; awayAbbr: string; abbrById: Record<string, string>; situation: MomentsContext | null; hideOvertime: boolean }) {
  const km = useMemo(() => keyMoments(plays, margin, sigma, undefined, situation, hideOvertime), [plays, margin, sigma, situation, hideOvertime]);
  const abbr = (s: 'home' | 'away') => (s === 'home' ? homeAbbr : awayAbbr);
  const runText = (r: Run) => `${abbr(r.side)} ${r.points}-0 (${playClock({ period: r.fromPeriod, clockSec: r.fromClockSec })} to ${playClock({ period: r.toPeriod, clockSec: r.toClockSec })})`;
  const chip = 'px-2 py-0.5 rounded-full bg-slate-500/10 text-slate-300 border border-slate-700';
  const kindTag = (k: PlayKind) => (
    <span className="inline-block px-1.5 rounded bg-slate-500/10 border border-slate-700 text-[10px] uppercase text-slate-400" data-testid="swing-kind">
      {KIND_LABEL[k]}
    </span>
  );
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
          <div className="text-xs text-slate-400">{km.situational ? 'No plays yet.' : 'No scoring yet.'}</div>
        ) : (
          <ol className="text-xs text-slate-300 space-y-1" data-testid="key-swings">
            {km.swings.map((s) => {
              const toward = s.delta >= 0 ? homeAbbr : awayAbbr;
              return (
                <li key={s.seq} className="font-mono" data-kind={s.kind}>
                  {kindTag(s.kind)}{' '}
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
      {km.situational && (
        <div>
          <div className="text-[11px] text-slate-500 font-mono mb-1">Defensive plays</div>
          {km.defensive.length === 0 ? (
            <div className="text-xs text-slate-400">No takeaways, sacks or fourth-down stops that moved the win probability yet.</div>
          ) : (
            <ol className="text-xs text-slate-300 space-y-1" data-testid="key-defensive">
              {km.defensive.map((d) => (
                <li key={d.seq} className="font-mono" data-kind={d.kind}>
                  {kindTag(d.kind)}{' '}
                  <TeamLink team={abbr(d.side)} className="font-bold">
                    {abbr(d.side)}
                  </TeamLink>{' '}
                  <span className="text-emerald-300">+{(d.gain * 100).toFixed(1)}% win probability</span> <span className="text-slate-500">{playClock(d)}</span> {d.text}
                </li>
              ))}
            </ol>
          )}
        </div>
      )}
      {km.turnovers.length > 0 && (
        <div>
          <div className="text-[11px] text-slate-500 font-mono mb-1">Turnovers</div>
          <ul className="text-xs text-slate-300 space-y-1" data-testid="key-turnovers">
            {km.turnovers.map((t) => (
              <li key={t.seq} className="font-mono">
                <span className="text-slate-500">{playClock(t)}</span> {t.teamId && abbrById[t.teamId] ? (
                  <>
                    <TeamLink team={abbrById[t.teamId]} className="font-bold">
                      {abbrById[t.teamId]}
                    </TeamLink>
                    <span className="font-bold">: </span>
                  </>
                ) : null}
                {t.text}
              </li>
            ))}
          </ul>
        </div>
      )}
      {km.situational ? (
        <p className="text-[11px] text-slate-500 max-w-3xl" data-testid="moments-note">
          Win probability here uses the score, the time left, and the down, distance, field position and possession at each snap, so a sack, a
          turnover or a fourth-down stop can be a swing. Each list keeps variety: no single kind of play (all touchdowns count as one kind) takes
          more than half of the swings while other kinds are available.
        </p>
      ) : (
        <p className="text-[11px] text-slate-500 max-w-3xl" data-testid="moments-note">
          Win probability here uses the score and the time left only; it does not know down, distance, field position or who has the ball, so
          a swing shows up when points go on the board.
        </p>
      )}
    </div>
  );
}

/**
 * Hot & cold vs. season (NFL_analytics#307): each ball carrier's scrimmage yards in this
 * game against what their season average predicts for the share of the game played so
 * far. The share, not the player's playing time, is the denominator — NFL box scores
 * report no snaps or minutes per player (see lib/live/hotCold.ts).
 */
export function HotColdTab({
  teams,
  abbrById,
  season,
  share,
  final = false,
}: {
  teams: BoxTeam[];
  abbrById: Record<string, string>;
  season: Readonly<Record<string, SeasonLine>>;
  share: number;
  final?: boolean;
}) {
  const pill: Record<string, string> = {
    hot: 'bg-rose-500/10 text-rose-300 border-rose-500/30',
    cold: 'bg-sky-500/10 text-sky-300 border-sky-500/30',
  };
  const label: Record<string, string> = { hot: 'Hot', cold: 'Cold', no_data: 'no season line' };
  const one = (v: number | null) => (v == null ? '–' : v.toFixed(1));
  const signed = (v: number | null) => (v == null ? '–' : v > 0 ? `+${v.toFixed(1)}` : v.toFixed(1));
  return (
    <div className="space-y-4">
      <div className="grid gap-4 xl:grid-cols-2">
        {teams.map((team) => (
          <div key={team.teamId} className="space-y-1 min-w-0">
            <div className="text-sm font-bold text-white">
              <TeamLink team={abbrById[team.teamId] ?? team.abbr}>{abbrById[team.teamId] ?? team.abbr}</TeamLink>
            </div>
            <div className="overflow-x-auto" tabIndex={0} role="region" aria-label={`${abbrById[team.teamId] ?? team.abbr} hot and cold`}>
              <table className="w-full text-xs font-mono text-slate-300" data-testid={`hotcold-${abbrById[team.teamId] ?? team.abbr}`}>
                <thead>
                  <tr>
                    <th className={thName}>Player</th>
                    {['Tch', 'Yds', 'TD', 'Exp.', 'Diff', 'Y/Tch', 'Season', 'Yds/G'].map((h) => (
                      <th key={h} className={th}>
                        {h}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {hotCold(gameLinesFromBox(team), season, share).map((r) => (
                    <tr key={r.id} className="border-t border-slate-800/60">
                      <td className={tdName}>
                        <PlayerName id={season[r.id]?.gsisId} name={r.name} className="inline-flex items-center min-h-6" />
                        {r.position && <span className="ml-1 text-[10px] text-slate-500">{r.position}</span>}
                        {label[r.status] && (
                          <span className={`ml-1.5 px-1.5 rounded-full border text-[10px] ${pill[r.status] ?? 'border-slate-700 text-slate-500'}`}>{label[r.status]}</span>
                        )}
                      </td>
                      <td className={td}>{r.touches}</td>
                      <td className={`${td} text-white`}>{r.yards}</td>
                      <td className={td}>{r.tds}</td>
                      <td className={td}>{one(r.expected)}</td>
                      <td className={td}>{signed(r.delta)}</td>
                      <td className={td}>{one(r.perTouch)}</td>
                      <td className={`${td} text-slate-500`}>{one(r.perTouchSeason)}</td>
                      <td className={`${td} text-slate-500`}>{one(r.seasonPerGame)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        ))}
      </div>
      <p className="text-[11px] text-slate-500 max-w-3xl">
        Yards are scrimmage yards: passing plus rushing plus receiving, so a quarterback who runs gets credit for both.
        Expected yards are the player&apos;s season yards per game times the share of a full game played so far
        ({Math.round(share * 100)}% {final ? 'complete' : 'elapsed'}), because an NFL box score reports no snaps or minutes
        per player to prorate by. Hot: {HOT_MIN_TOUCHES}+ touches and at least max({MARGIN_YARDS} yards, {Math.round(MARGIN_SHARE * 100)}%)
        above expected. Cold: {COLD_MIN_TOUCHES}+ touches and that far below. Nothing is labeled before{' '}
        {Math.round(GAME_SHARE_FLOOR * 100)}% of the game has gone, since a few snaps cannot tell a quiet night from a
        changed role. Season lines come from this site&apos;s player data as of the last refresh
        {final ? ', so they can include this game' : ''}.
      </p>
    </div>
  );
}

/** The full name of a quarterback the QB-change detector knows by play-text short form ("P.Mahomes"); the short form is only a match key. A name the roster does not list stays as the feed spells it. */
function qbFullName(rosters: LiveQbRosters | null, abbr: string, short: string | null): string | null {
  if (short === null) return null;
  return rosters?.teams[abbr]?.qbs.find((q) => q.short === short)?.name ?? short;
}

export function GameDetail({ gameId, live, homeAbbr, awayAbbr, margin, sigma, situationModel = false, wpModel = null, qbRosters = null, seasonLines = null, onQbChange, variant = 'card', playoff }: GameDetailProps) {
  const hideOvertime = !!playoff;
  const inPanel = variant === 'panel';
  const [tab, setTab] = useState<DetailTab>('flow');
  const summary = useLiveSummary(live.eventId, live.state);
  // Away team first, matching the "AWAY @ HOME" order used on the cards.
  const teams = useMemo(() => {
    const t = summary.box?.teams ?? [];
    return [...t].sort((a, b) => Number(a.teamId === live.home.espnId) - Number(b.teamId === live.home.espnId));
  }, [summary.box, live.home.espnId]);
  const abbrById = useMemo(() => ({ [live.home.espnId]: homeAbbr, [live.away.espnId]: awayAbbr }), [live.home.espnId, live.away.espnId, homeAbbr, awayAbbr]);
  const ready = summary.status !== 'loading';
  // Situation context for the curve and key moments: only with a shipped model. The live scoreboard
  // situation stands in for the snap after the newest play. Timeouts are left out (playWp.ts).
  const sit = live.situation;
  const current: LiveWpState | null = useMemo(
    () =>
      live.state === 'in' && sit
        ? {
            lead: live.home.score - live.away.score,
            period: live.period,
            clockSec: live.clockSec,
            pregameMargin: margin,
            poss: sit.possSide,
            down: sit.down,
            ydsToGo: sit.distance,
            yardline100: sit.yardline100,
            homeTimeouts: null,
            awayTimeouts: null,
          }
        : null,
    [live.state, live.home.score, live.away.score, live.period, live.clockSec, margin, sit],
  );
  const situation: MomentsContext | null = useMemo(
    () =>
      wpModel && wpModel.status === 'shipped'
        ? { homeId: live.home.espnId, awayId: live.away.espnId, homeAbbr: live.home.abbr, awayAbbr: live.away.abbr, model: wpModel, current }
        : null,
    [wpModel, live.home.espnId, live.away.espnId, live.home.abbr, live.away.abbr, current],
  );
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
  // Drive heat input: home WP after each play (plays in game order), the same series the Game flow curve
  // uses (situation-aware with the shipped model, score-and-clock without), and the pregame number at 0-0.
  const kickoffHomeWp = liveHomeWp({ state: 'pre', lead: 0, period: 1, clockSec: 0, margin, sigma });
  const driveWps = useMemo(
    () =>
      situation
        ? playHomeWps(summary.plays, { ...situation, margin, sigma, hideOvertime })
        : [...summary.plays]
            .sort((a, b) => a.order - b.order)
            .map((p) => hideOvertime && p.period > REGULATION_PERIODS ? null : liveHomeWp({ state: 'in', lead: p.homeScore - p.awayScore, period: p.period, clockSec: p.clockSec, margin, sigma })),
    [summary.plays, margin, sigma, situation, hideOvertime],
  );
  const homeChange = qbChanges.some((c) => c.abbr === homeAbbr);
  const awayChange = qbChanges.some((c) => c.abbr === awayAbbr);
  useEffect(() => {
    onQbChange?.({ home: homeChange, away: awayChange });
  }, [onQbChange, homeChange, awayChange]);

  return (
    <section
      className={inPanel ? 'space-y-3 min-w-0' : 'bg-surface-raised border border-slate-800 rounded-xl p-4 space-y-3'}
      data-testid={`live-detail-${gameId}`}
      data-variant={variant} aria-label={`${awayAbbr} at ${homeAbbr} game detail`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="font-mono text-white text-sm">
          <TeamLink team={awayAbbr} className="font-bold">
            {awayAbbr}
          </TeamLink>{' '}
          {live.away.score} <span className="text-slate-500">@</span>{' '}
          <TeamLink team={homeAbbr} className="font-bold">
            {homeAbbr}
          </TeamLink>{' '}
          {live.home.score}{' '}
          <span className="text-xs text-slate-400">{live.detail}</span>
          {qbChanges.map(({ abbr, state }) => (
            <span
              key={abbr}
              data-testid={`qb-change-${abbr}`}
              className="ml-2 text-[11px] font-mono uppercase px-2 py-0.5 rounded-full bg-sky-500/10 text-sky-300 border border-sky-500/30"
            >
              {abbr} QB change: {qbFullName(qbRosters, abbr, state.backup)} in for {qbFullName(qbRosters, abbr, state.starter)}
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
      {playoff && (
        <div className="space-y-0.5 text-[11px] text-slate-400" data-testid={`live-detail-playoff-${gameId}`}>
          <div className="font-mono font-semibold text-slate-300">
            {playoff.roundLabel}
            {playoff.neutralSite && <span className="font-normal"> · {NEUTRAL_SITE_LABEL}</span>}
          </div>
          <p>{hidesLiveNumber(playoff, live.period) ? PLAYOFF_OT_TEXT : PLAYOFF_REG_NOTE}</p>
        </div>
      )}
      <div
        role="tablist"
        aria-label="Game detail views"
        className={`flex gap-1 border-b border-slate-800 ${inPanel ? 'overflow-x-auto overflow-y-hidden' : 'flex-wrap'}`}
        data-testid="live-tabs"
      >
        {DETAIL_TABS.map((t) => (
          <button
            key={t.id}
            type="button"
            role="tab"
            id={`tab-${gameId}-${t.id}`}
            aria-selected={tab === t.id}
            aria-controls={`panel-${gameId}`}
            onClick={() => setTab(t.id)}
            className={`px-3 py-1.5 text-xs font-mono -mb-px border-b-2 whitespace-nowrap ${tab === t.id ? 'border-emerald-400 text-white' : 'border-transparent text-slate-400 hover:text-slate-200'}`}
          >
            {t.label}
          </button>
        ))}
      </div>
      <div role="tabpanel" id={`panel-${gameId}`} aria-labelledby={`tab-${gameId}-${tab}`}>
        {summary.status === 'unavailable' && <div className="text-xs text-slate-400 mb-2">Play-by-play unavailable right now; retrying.</div>}
        {summary.status === 'loading' && <div className="text-xs text-slate-400">Loading play-by-play…</div>}
        {tab === 'flow' && ready && <FlowTab plays={summary.plays} margin={margin} sigma={sigma} homeAbbr={homeAbbr} situationModel={situationModel} situation={situation} hideOvertime={hideOvertime} />}
        {tab === 'box' && ready && (teams.length === 2 ? (
          <div className="grid gap-4 xl:grid-cols-2">
            {teams.map((t) => (
              <BoxTeamTables key={t.teamId} team={t} season={seasonLines} />
            ))}
          </div>
        ) : (
          <div className="text-xs text-slate-400">Box score not available yet.</div>
        ))}
        {tab === 'team' && ready && (summary.teamStats ? <TeamStatsTab lines={summary.teamStats} awayId={live.away.espnId} /> : <div className="text-xs text-slate-400">Team stats not available yet.</div>)}
        {tab === 'drives' && ready && (
          <DrivesTab
            drives={summary.drives}
            plays={summary.plays}
            homeId={live.home.espnId}
            awayId={live.away.espnId}
            homeWps={driveWps}
            kickoffHomeWp={kickoffHomeWp}
            wpBasis={situation ? 'situation' : 'score-clock'}
          />
        )}
        {tab === 'moments' && ready && <MomentsTab plays={summary.plays} margin={margin} sigma={sigma} homeAbbr={homeAbbr} awayAbbr={awayAbbr} abbrById={abbrById} situation={situation} hideOvertime={hideOvertime} />}
        {tab === 'hotcold' && ready && (teams.length !== 2 ? (
          <div className="text-xs text-slate-400">Box score not available yet.</div>
        ) : !seasonLines ? (
          <div className="text-xs text-slate-400">Season lines not available right now, so there is nothing to compare this game with.</div>
        ) : (
          <HotColdTab teams={teams} abbrById={abbrById} season={seasonLines} share={gameShare(live.period, live.clockSec, live.state === 'post')} final={live.state === 'post'} />
        ))}
      </div>
    </section>
  );
}
