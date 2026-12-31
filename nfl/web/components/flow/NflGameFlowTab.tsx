'use client';

/**
 * "Game flow" tab of the past-game modal (NFL_analytics#288): loads the
 * archived play-by-play (public/data/flow/<ESPN event id>.json) when opened
 * and replays it one drive at a time. Everything shown (score, chart, stat
 * lines, drive heat) is computed from plays[0..index]. The win-probability
 * curve and drive heat read the per-play homeWp stored at archive time; they
 * are never recomputed here, so a refit of the live model does not move them.
 */
import React, { useEffect, useMemo, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import { FlowArchiveSchema, type FlowArchive } from '@/lib/flow/archiveSchema';
import { archiveDrivesToLive, archivePlaysToLive, nflBursts, nflStatLinesAt, type NflSideLine } from '@/lib/flow/nflReplay';
import { burstOf } from '@/lib/flow/replay';
import { formatClock, gameSecondsAt, periodEndGameSec, periodLabel, periodStartGameSec, REGULATION_GAME_SEC, REGULATION_PERIODS } from '@/lib/live/liveClock';
import { liveHomeWp } from '@/components/fo-shared/live/wp/nflLiveWp';
import { playHomeWps } from '@/lib/live/playWp';
import { PLAYOFF_OT_TEXT } from '@/lib/live/playoffGames';
import { DrivesTab } from '@/components/live/GameDetail';
import { GameAwardsCard } from './GameAwardsCard';
import { usePlayerNames } from '../usePlayerNames';
import { FlowChart } from './FlowChart';
import { ReplayControls } from './ReplayControls';
import { useReplay } from './useReplay';

export const NO_REPLAY_MESSAGE = 'No replay archived for this game.';

export interface NflGameFlowTabProps {
  /** ESPN event id; null when the game has none (no archive can exist). */
  espnEventId: string | null;
  /** A playoff game: no win probability in overtime (NFL_analytics#516). The archive still stores it; only the display drops it. */
  playoff?: boolean;
}

type Load = { status: 'loading' } | { status: 'missing' } | { status: 'error'; error: string } | { status: 'ok'; archive: FlowArchive };

export function NflGameFlowTab({ espnEventId, playoff = false }: NflGameFlowTabProps) {
  const [load, setLoad] = useState<Load>(espnEventId ? { status: 'loading' } : { status: 'missing' });
  useEffect(() => {
    if (!espnEventId) {
      setLoad({ status: 'missing' });
      return;
    }
    let cancelled = false;
    setLoad({ status: 'loading' });
    (async () => {
      try {
        const res = await fetch(`${BASE_PATH}/data/flow/${encodeURIComponent(espnEventId)}.json`);
        if (res.status === 404) {
          if (!cancelled) setLoad({ status: 'missing' });
          return;
        }
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        const parsed = FlowArchiveSchema.safeParse(await res.json());
        if (cancelled) return;
        if (!parsed.success || parsed.data.sport !== 'nfl') setLoad({ status: 'error', error: 'The archived file did not pass its contract.' });
        else setLoad({ status: 'ok', archive: parsed.data });
      } catch (e) {
        if (!cancelled) setLoad({ status: 'error', error: e instanceof Error ? e.message : 'Failed to load' });
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [espnEventId]);

  if (load.status === 'loading') return <p className="text-xs text-slate-400 py-8 text-center">Loading the replay...</p>;
  if (load.status === 'missing' || (load.status === 'ok' && load.archive.plays.length === 0)) {
    return (
      <p className="py-12 text-center text-sm text-slate-300" data-testid="flow-missing">
        {NO_REPLAY_MESSAGE}
      </p>
    );
  }
  if (load.status === 'error') {
    return (
      <p className="py-12 text-center text-sm text-amber-300" data-testid="flow-error">
        The replay could not be loaded ({load.error}).
      </p>
    );
  }
  return <Replay archive={load.archive} playoff={playoff} />;
}

function Replay({ archive: a, playoff }: { archive: FlowArchive; playoff: boolean }) {
  const bursts = useMemo(() => nflBursts(a), [a]);
  const live = useMemo(() => archivePlaysToLive(a), [a]);
  const r = useReplay(bursts, a.plays.length);
  const playerNames = usePlayerNames();
  const gsisByEspn = playerNames ? playerNames.espnToGsis : null;
  const i = r.index;

  const { margin, sigma } = a.wpInputs;
  const pregame = margin != null && sigma != null ? { margin, sigma } : null;
  // Home win probability after each play, as stored at archive time; null when the archive has no pre-game inputs.
  const wps = useMemo(() => {
    const stored = a.plays.map((p) => p.homeWp);
    return stored.every((w): w is number => w != null) ? stored : null;
  }, [a.plays]);
  // Kickoff value as the live companion computes it (GameDetail), from the archived inputs; null (no figure) without them.
  const kickoffHomeWp = pregame && wps ? liveHomeWp({ state: 'pre', lead: 0, period: 1, clockSec: 0, ...pregame }) : null;
  // The drive heat labels its basis: 'situation' when the stored values are not the plain score-and-clock formula.
  const wpBasis = useMemo<'score-clock' | 'situation'>(() => {
    const { margin: m, sigma: s } = a.wpInputs;
    if (m == null || s == null || !wps) return 'score-clock';
    const plain = playHomeWps(live, { homeId: a.home.id, awayId: a.away.id, homeAbbr: a.home.abbr, awayAbbr: a.away.abbr, margin: m, sigma: s, model: null, current: null });
    return plain.some((w, k) => w == null || Math.abs(w - wps[k]) > 1e-9) ? 'situation' : 'score-clock';
  }, [a.wpInputs, wps, live, a.home, a.away]);
  // Without a projection the chart shows the home lead instead, scaled to this game's largest lead.
  const maxLead = Math.max(1, ...a.plays.map((p) => Math.abs(p.homeScore - p.awayScore)));
  // Playoff overtime has no number: those plays are left off the curve, the heat and the readout.
  const hideOvertime = playoff && a.periods > REGULATION_PERIODS;
  const shownWps = useMemo<(number | null)[] | null>(
    () => (wps && hideOvertime ? wps.map((w, k) => (a.plays[k].period > REGULATION_PERIODS ? null : w)) : wps),
    [wps, hideOvertime, a.plays],
  );
  const ys: (number | null)[] = shownWps ?? a.plays.map((p) => 0.5 + (p.homeScore - p.awayScore) / (2 * maxLead));
  const xs = useMemo(() => a.plays.map((p) => gameSecondsAt(p.period, p.clockSec)), [a.plays]);
  const maxX = Math.max(REGULATION_GAME_SEC, periodEndGameSec(a.periods), ...xs);
  const dividers = Array.from({ length: a.periods - 1 }, (_, k) => periodStartGameSec(k + 2));

  const play = i >= 0 ? a.plays[i] : null;
  const lines = nflStatLinesAt(a, i);
  const drives = useMemo(() => archiveDrivesToLive(a, i), [a, i]);
  const playsSoFar = useMemo(() => live.slice(0, i + 1), [live, i]);
  const wpsSoFar = useMemo(() => shownWps?.slice(0, i + 1), [shownWps, i]);
  const k = burstOf(bursts, i);
  const burstPlays = k >= 0 ? a.plays.slice(bursts[k].start, i + 1) : [];
  const clock = play ? `${periodLabel(play.period)} ${formatClock(play.clockSec)}` : 'Before kickoff';
  // Null (no figure) before kickoff when the kickoff number cannot be computed; never a stand-in 50%.
  const homeWpNow = !wps ? null : i >= 0 ? ys[i] : kickoffHomeWp;

  return (
    <div className="space-y-4" data-testid="flow-replay">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="font-mono text-white text-sm" data-testid="flow-score">
          <span className="font-bold">{a.away.abbr}</span> {lines.away.score} <span className="text-slate-500">@</span> <span className="font-bold">{a.home.abbr}</span>{' '}
          {lines.home.score} <span className="text-xs text-slate-400">{clock}</span>
        </div>
        <div className="text-[11px] text-slate-400 font-mono">
          Play {i + 1} of {a.plays.length}
          {homeWpNow != null && ` · ${a.home.abbr} win probability ${(homeWpNow * 100).toFixed(0)}%`}
        </div>
      </div>

      <ReplayControls
        playing={r.playing}
        speed={r.speed}
        atStart={i < 0}
        atEnd={i >= a.plays.length - 1}
        onBack={r.back}
        onTogglePlay={r.togglePlay}
        onForward={r.forward}
        onSpeed={r.setSpeed}
        burstLabel="drive"
      />

      <div className="space-y-1">
        <div className="text-[11px] text-slate-500 font-mono">
          {wps
            ? `${a.home.abbr} win probability over the whole game (above the line favors ${a.home.abbr}); the solid part is the replay so far.`
            : `${a.home.abbr} lead over the whole game (above the line ${a.home.abbr} leads); no pre-game projection was archived for this game, so no win probability is shown.`}{' '}
          Click or drag on the chart to jump.
        </div>
        {wps && hideOvertime && (
          <p className="text-[11px] text-slate-400" data-testid="flow-playoff-ot">
            {PLAYOFF_OT_TEXT}
          </p>
        )}
        <FlowChart
          xs={xs}
          ys={ys}
          // Where the line starts. The lead chart's zero line is 0.5; a WP chart starts at the kickoff
          // number (the archive contract stores homeWp only with its pre-game inputs, so it exists).
          y0={wps ? (kickoffHomeWp ?? ys[0] ?? 0.5) : 0.5}
          index={i}
          maxX={maxX}
          dividers={dividers}
          label={wps ? `${a.home.abbr} win probability, replay` : `${a.home.abbr} lead, replay`}
          valueText={`${clock}, ${a.away.abbr} ${lines.away.score} ${a.home.abbr} ${lines.home.score}`}
          onSeek={r.seek}
          onBack={r.back}
          onForward={r.forward}
        />
      </div>

      <StatLines awayAbbr={a.away.abbr} homeAbbr={a.home.abbr} away={lines.away} home={lines.home} />

      <GameAwardsCard archive={a} index={i} gsisByEspn={gsisByEspn} />

      {burstPlays.length > 0 && (
        <ul className="text-xs text-slate-300 space-y-0.5 font-mono" data-testid="flow-burst-plays">
          {burstPlays.map((p) => (
            <li key={p.order}>
              <span className="text-slate-500">
                {periodLabel(p.period)} {formatClock(p.clockSec)}
              </span>
              {p.nfl?.downDistance && <span className="text-slate-400"> {p.nfl.downDistance}{p.nfl.ballOn ? ` at ${p.nfl.ballOn}` : ''}:</span>} {p.text}
            </li>
          ))}
        </ul>
      )}

      <DrivesTab
        drives={drives}
        plays={playsSoFar}
        homeId={a.home.id}
        awayId={a.away.id}
        homeWps={wpsSoFar}
        kickoffHomeWp={kickoffHomeWp}
        wpBasis={wpBasis}
      />
    </div>
  );
}

const STAT_ROWS: { key: keyof NflSideLine; label: string }[] = [
  { key: 'score', label: 'Points' },
  { key: 'drives', label: 'Drives' },
  { key: 'scoringDrives', label: 'Scoring drives' },
  { key: 'scrimmagePlays', label: 'Plays from scrimmage' },
  { key: 'scrimmageYards', label: 'Yards from scrimmage' },
  { key: 'turnovers', label: 'Turnovers' },
];

function StatLines({ awayAbbr, homeAbbr, away, home }: { awayAbbr: string; homeAbbr: string; away: NflSideLine; home: NflSideLine }) {
  return (
    <table className="text-xs font-mono text-slate-300" data-testid="flow-stat-lines">
      <thead>
        <tr>
          <th className="px-2 py-1 text-left text-slate-400 font-semibold">So far</th>
          <th className="px-2 py-1 text-right text-slate-400 font-semibold">{awayAbbr}</th>
          <th className="px-2 py-1 text-right text-slate-400 font-semibold">{homeAbbr}</th>
        </tr>
      </thead>
      <tbody>
        {STAT_ROWS.map((row) => (
          <tr key={row.key} className="border-t border-slate-800/60">
            <td className="px-2 py-0.5">{row.label}</td>
            <td className="px-2 py-0.5 text-right tabular-nums">{away[row.key]}</td>
            <td className="px-2 py-0.5 text-right tabular-nums">{home[row.key]}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}
