'use client';

/**
 * Defence deterrence and contest charts (front-office#339, NF-1): a field grid for passes
 * (3 directions x 2 depths) and a lane chart for runs (7 lanes), for one defence.
 *
 * Diverging scale that never relies on colour alone: every shown figure carries a signed
 * number, a ▲/▼ glyph and a bar whose side (and, above expected, a hatch pattern) gives the
 * direction. Early reads are greyed, unranked and labelled with their sample; hidden figures
 * show only their play count. The percentile is shown for ranked figures; the z-score only in
 * the tooltip and the detail panel.
 */
import React, { useMemo, useState } from 'react';
import {
  PASS_CELL_ORDER,
  RUN_LANE_ORDER,
  STAT_LABEL,
  cellLabel,
  directionGlyph,
  figureSentence,
  figureTooltip,
  formatShift,
  headlineSentence,
  ordinal,
  scaleMax,
  tierLabel,
  type DeterrenceFamily,
  type DeterrenceFigure,
  type DeterrenceStat,
  type DeterrenceTeam,
  type PassCell,
  type RunLane,
} from '@/lib/defenceDeterrence';

const STATS: DeterrenceStat[] = ['deterrence', 'success_rate', 'epa_per_play'];
const HATCH = 'repeating-linear-gradient(45deg, transparent 0 3px, rgb(0 0 0 / 0.35) 3px 5px)';

export interface DefenceDeterrencePanelProps {
  team: DeterrenceTeam;
  season: number;
  throughWeek: number;
  limits: string[];
  /** Heading level offset: the passing view nests these under an h2, the team page under its section h2. */
  headingLevel?: 3 | 4;
}

type Selected = { family: DeterrenceFamily; id: string } | null;

function Bar({ f, max, orientation }: { f: DeterrenceFigure; max: number; orientation: 'h' | 'v' }) {
  if (f.tier === 'hidden' || f.value === null) return null;
  const pctLen = Math.min(50, (Math.abs(f.value) / max) * 50);
  const above = f.value > 0;
  const colour = f.tier === 'early_read' ? 'bg-slate-500' : above ? 'bg-amber-500' : 'bg-sky-500';
  const style: React.CSSProperties =
    orientation === 'h'
      ? { position: 'absolute', top: 0, bottom: 0, width: `${pctLen}%`, [above ? 'left' : 'right']: '50%' }
      : { position: 'absolute', left: 0, right: 0, height: `${pctLen}%`, [above ? 'bottom' : 'top']: '50%' };
  if (above) style.backgroundImage = HATCH;
  return <span aria-hidden="true" className={`${colour} rounded-sm`} style={style} data-direction={above ? 'above' : 'below'} />;
}

function FigureText({ f, stat }: { f: DeterrenceFigure; stat: DeterrenceStat }) {
  if (f.tier === 'hidden' || f.value === null) {
    return <span className="text-xs text-slate-400">Not reliable yet</span>;
  }
  return (
    <span className={`font-mono text-sm font-bold ${f.tier === 'early_read' ? 'text-slate-300' : 'text-slate-100'}`}>
      <span aria-hidden="true">{directionGlyph(f.value)} </span>
      {formatShift(f.value, stat)}
    </span>
  );
}

function TierNote({ f }: { f: DeterrenceFigure }) {
  if (f.tier === 'ranked' && f.percentile !== null) {
    return <span className="text-[11px] text-slate-300">{ordinal(f.percentile)} percentile</span>;
  }
  if (f.tier === 'early_read') return <span className="text-[11px] italic text-slate-400">Early read</span>;
  return null;
}

function cellClasses(f: DeterrenceFigure, selected: boolean): string {
  const base = 'relative flex flex-col items-center justify-center gap-0.5 p-2 text-center focus:outline-none focus-visible:ring-2 focus-visible:ring-indigo-400';
  const tier =
    f.tier === 'ranked'
      ? 'bg-slate-900 border border-slate-600'
      : f.tier === 'early_read'
        ? 'bg-slate-900/60 border border-dashed border-slate-600 opacity-90'
        : 'bg-slate-950 border border-dotted border-slate-700';
  return `${base} ${tier} ${selected ? 'ring-2 ring-indigo-400' : ''}`;
}

function PassGrid({
  cells,
  stat,
  selected,
  onSelect,
}: {
  cells: PassCell[];
  stat: DeterrenceStat;
  selected: Selected;
  onSelect: (s: Selected) => void;
}) {
  const byId = new Map(cells.map((c) => [c.id, c]));
  const max = scaleMax(cells, stat);
  return (
    <div className="rounded-lg border border-emerald-900/60 bg-emerald-950/20 p-2" data-testid="deterrence-pass-grid">
      <div className="mb-1 grid grid-cols-3 text-center text-[11px] uppercase tracking-wide text-slate-400" aria-hidden="true">
        <span>Left</span>
        <span>Middle</span>
        <span>Right</span>
      </div>
      <div className="grid grid-cols-3 gap-1" role="group" aria-label="Pass grid: deep row above, short row below">
        {PASS_CELL_ORDER.map((id) => {
          const c = byId.get(id);
          if (!c) return <div key={id} />;
          const f = c[stat];
          const isSel = selected?.family === 'pass' && selected.id === id;
          return (
            <button
              key={id}
              type="button"
              className={`${cellClasses(f, isSel)} min-h-[5.5rem]`}
              title={figureTooltip('pass', id, stat, f)}
              aria-pressed={isSel}
              data-testid="deterrence-pass-cell"
              data-cell={id}
              data-tier={f.tier}
              onClick={() => onSelect(isSel ? null : { family: 'pass', id })}
            >
              <span className="relative z-10 text-[11px] text-slate-400">{cellLabel(id)}</span>
              <span className="sr-only">{figureSentence('pass', id, stat, f)}</span>
              <span className="relative z-10">
                <FigureText f={f} stat={stat} />
              </span>
              <span className="relative z-10 flex flex-col items-center">
                <TierNote f={f} />
                <span className="text-[11px] text-slate-400">{c.plays} passes</span>
              </span>
              <span className="absolute inset-x-2 bottom-1 h-1.5" aria-hidden="true">
                <span className="absolute inset-y-0 left-1/2 w-px bg-slate-500" />
                <Bar f={f} max={max} orientation="h" />
              </span>
            </button>
          );
        })}
      </div>
      <div className="mt-1 border-t-2 border-slate-400 pt-0.5 text-center text-[11px] text-slate-400" aria-hidden="true">
        Line of scrimmage
      </div>
    </div>
  );
}

function LaneChart({
  lanes,
  stat,
  selected,
  onSelect,
}: {
  lanes: RunLane[];
  stat: DeterrenceStat;
  selected: Selected;
  onSelect: (s: Selected) => void;
}) {
  const byId = new Map(lanes.map((c) => [c.id, c]));
  const max = scaleMax(lanes, stat);
  return (
    <div className="rounded-lg border border-emerald-900/60 bg-emerald-950/20 p-2" data-testid="deterrence-run-lanes">
      <div className="grid grid-cols-7 gap-1" role="group" aria-label="Run lanes from left end to right end">
        {RUN_LANE_ORDER.map((id) => {
          const c = byId.get(id);
          if (!c) return <div key={id} />;
          const f = c[stat];
          const isSel = selected?.family === 'run' && selected.id === id;
          return (
            <button
              key={id}
              type="button"
              className={`${cellClasses(f, isSel)} min-h-[9rem] justify-between`}
              title={figureTooltip('run', id, stat, f)}
              aria-pressed={isSel}
              data-testid="deterrence-run-lane"
              data-lane={id}
              data-tier={f.tier}
              onClick={() => onSelect(isSel ? null : { family: 'run', id })}
            >
              <span className="text-[11px] leading-tight text-slate-400">{cellLabel(id)}</span>
              <span className="sr-only">{figureSentence('run', id, stat, f)}</span>
              <span className="relative block h-12 w-3" aria-hidden="true">
                <span className="absolute inset-x-0 top-1/2 h-px -translate-x-1 bg-slate-500" style={{ width: '1.25rem' }} />
                <Bar f={f} max={max} orientation="v" />
              </span>
              <FigureText f={f} stat={stat} />
              <span className="flex flex-col items-center">
                <TierNote f={f} />
                <span className="text-[11px] text-slate-400">{c.plays} runs</span>
              </span>
            </button>
          );
        })}
      </div>
    </div>
  );
}

function DetailPanel({ family, cell, stat }: { family: DeterrenceFamily; cell: PassCell | RunLane; stat: DeterrenceStat }) {
  return (
    <div className="rounded-lg border border-slate-700 bg-surface/60 p-3 text-sm" data-testid="deterrence-detail" aria-live="polite">
      <p className="font-semibold text-slate-100">
        {cellLabel(cell.id)} {family === 'pass' ? 'passes' : 'runs'} against this defence ({cell.plays} plays)
      </p>
      <table className="mt-2 w-full text-xs">
        <thead>
          <tr className="text-left text-slate-400">
            <th scope="col" className="py-1 pr-2 font-semibold">Figure</th>
            <th scope="col" className="py-1 pr-2 text-right font-semibold">Against this defence</th>
            <th scope="col" className="py-1 pr-2 text-right font-semibold">Same offences vs others</th>
            <th scope="col" className="py-1 pr-2 text-right font-semibold">Shift (95% interval)</th>
            <th scope="col" className="py-1 pr-2 text-right font-semibold">Percentile</th>
            <th scope="col" className="py-1 text-right font-semibold">z-score</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-slate-800/60 text-slate-200">
          {STATS.map((s) => {
            const f = cell[s];
            const shown = f.tier !== 'hidden' && f.value !== null;
            const unit = s === 'epa_per_play' ? '' : '%';
            const d = s === 'epa_per_play' ? 3 : 1;
            return (
              <tr key={s} data-tier={f.tier} className={s === stat ? 'font-semibold' : ''}>
                <th scope="row" className="py-1 pr-2 text-left font-normal">
                  {s === 'deterrence' ? (family === 'pass' ? 'Share of passes' : 'Share of runs') : STAT_LABEL[s]}
                  <span className="block text-[11px] text-slate-400">{tierLabel(f)}</span>
                </th>
                <td className="py-1 pr-2 text-right font-mono">{shown && f.observed !== null ? `${f.observed.toFixed(d)}${unit}` : '—'}</td>
                <td className="py-1 pr-2 text-right font-mono">{shown && f.expected !== null ? `${f.expected.toFixed(d)}${unit}` : '—'}</td>
                <td className="py-1 pr-2 text-right font-mono">
                  {shown
                    ? `${formatShift(f.value as number, s)}${f.lo !== null && f.hi !== null ? ` (${formatShift(f.lo, s)} to ${formatShift(f.hi, s)})` : ''}`
                    : '—'}
                </td>
                <td className="py-1 pr-2 text-right font-mono">{f.tier === 'ranked' && f.percentile !== null ? ordinal(f.percentile) : '—'}</td>
                <td className="py-1 text-right font-mono">{f.tier === 'ranked' && f.z !== null ? f.z.toFixed(2) : '—'}</td>
              </tr>
            );
          })}
        </tbody>
      </table>
      <p className="mt-2 text-xs text-slate-300">{figureSentence(family, cell.id, stat, cell[stat])}</p>
    </div>
  );
}

export function DefenceDeterrencePanel({ team, season, throughWeek, limits, headingLevel = 3 }: DefenceDeterrencePanelProps) {
  const [stat, setStat] = useState<DeterrenceStat>('deterrence');
  const [selected, setSelected] = useState<Selected>(null);
  const H = (headingLevel === 3 ? 'h3' : 'h4') as 'h3' | 'h4';
  const selectedCell = useMemo(() => {
    if (!selected) return null;
    const list: (PassCell | RunLane)[] = selected.family === 'pass' ? team.pass_grid : team.run_lanes;
    return list.find((c) => c.id === selected.id) ?? null;
  }, [selected, team]);

  return (
    <div className="space-y-4" data-testid="deterrence-panel" data-team={team.team}>
      <p className="text-xs text-slate-400">
        {season} season through week {throughWeek}: {team.games} games, {team.pass_plays} charted passes and {team.run_plays} designed
        runs against this defence.
      </p>
      <div className="flex flex-wrap items-center gap-2" role="group" aria-label="Figure shown">
        {STATS.map((s) => (
          <button
            key={s}
            type="button"
            aria-pressed={stat === s}
            data-testid={`deterrence-stat-${s}`}
            onClick={() => setStat(s)}
            className={`rounded-md border px-2.5 py-1 text-xs font-medium ${
              stat === s ? 'border-indigo-400 bg-indigo-500/15 text-slate-100' : 'border-slate-700 text-slate-300 hover:border-slate-500'
            }`}
          >
            {STAT_LABEL[s]}
          </button>
        ))}
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        <section aria-labelledby={`deter-pass-${team.team}`} className="space-y-2">
          <H id={`deter-pass-${team.team}`} className="text-sm font-semibold text-slate-100">
            Pass grid
          </H>
          <p className="text-sm text-slate-300" data-testid="deterrence-pass-sentence">
            {stat === 'deterrence' ? headlineSentence(team, 'pass') : `${STAT_LABEL[stat]} by cell, against this defence compared with the same offences against other defences.`}
          </p>
          <PassGrid cells={team.pass_grid} stat={stat} selected={selected} onSelect={setSelected} />
        </section>
        <section aria-labelledby={`deter-run-${team.team}`} className="space-y-2">
          <H id={`deter-run-${team.team}`} className="text-sm font-semibold text-slate-100">
            Run lanes
          </H>
          <p className="text-sm text-slate-300" data-testid="deterrence-run-sentence">
            {stat === 'deterrence' ? headlineSentence(team, 'run') : `${STAT_LABEL[stat]} by lane, against this defence compared with the same offences against other defences.`}
          </p>
          <LaneChart lanes={team.run_lanes} stat={stat} selected={selected} onSelect={setSelected} />
        </section>
      </div>
      {selected && selectedCell ? <DetailPanel family={selected.family} cell={selectedCell} stat={stat} /> : null}
      <div className="text-xs text-slate-400" data-testid="deterrence-legend">
        <p>
          <span aria-hidden="true">▲ </span>
          <span className="inline-block h-2 w-4 rounded-sm bg-amber-500 align-middle" style={{ backgroundImage: HATCH }} aria-hidden="true" />{' '}
          above what the same offences did against other defences ·{' '}
          <span aria-hidden="true">▼ </span>
          <span className="inline-block h-2 w-4 rounded-sm bg-sky-500 align-middle" aria-hidden="true" /> below · greyed with a dashed
          border: early read, unranked · dotted: hidden, below the reliability bar. Select a cell or lane for the detail, with the interval and
          z-score.
        </p>
        <ul className="mt-2 list-disc space-y-0.5 pl-4" data-testid="deterrence-limits">
          {limits.map((l) => (
            <li key={l}>{l}</li>
          ))}
        </ul>
      </div>
    </div>
  );
}

export default DefenceDeterrencePanel;
