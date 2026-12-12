'use client';

/**
 * Defence deterrence and contest charts (front-office#339, NF-1): a field grid for passes
 * (3 directions x 2 depths) and a lane chart for runs (7 lanes), for one defence.
 *
 * Coarser groupings (front-office#358, NF-1b): each family also has direction-only and
 * depth-only (passes) or direction-only and inside/outside (runs) groupings. Each section opens
 * on the published default grouping (the finest where most figures pass the reliability bars);
 * the grid and the seven lanes stay as the detail view. Contest pooled across all cells is
 * shown under each chart.
 *
 * Diverging scale that never relies on colour alone: every shown figure carries a signed
 * number, a ▲/▼ glyph and a bar whose side (and, above expected, a hatch pattern) gives the
 * direction. Early reads are greyed, unranked and labelled with their sample; hidden figures
 * show only their play count. The percentile is shown for ranked figures; the z-score only in
 * the tooltip and the detail panel.
 */
import React, { useMemo, useState } from 'react';
import {
  COARSE_ORDER,
  FAMILY_VIEWS,
  PASS_CELL_ORDER,
  RUN_LANE_ORDER,
  STAT_LABEL,
  VIEW_LABEL,
  cellLabel,
  defaultViewFor,
  directionGlyph,
  figureSentence,
  figureTooltip,
  formatShift,
  headlineSentence,
  isCoarseView,
  ordinal,
  scaleMax,
  tierLabel,
  viewCells,
  type CoarseViewId,
  type DefaultView,
  type DeterrenceFamily,
  type DeterrenceFigure,
  type DeterrenceStat,
  type DeterrenceTeam,
  type DeterrenceViewId,
  type GroupCell,
  type PassCell,
  type PooledContest,
  type RunLane,
} from '@/lib/defenceDeterrence';
import { DivergingBar, HATCH, LaneChart, laneCellClasses, type LaneChartItem } from '@/components/lanes/LaneChart';

const STATS: DeterrenceStat[] = ['deterrence', 'success_rate', 'epa_per_play'];

export interface DefenceDeterrencePanelProps {
  team: DeterrenceTeam;
  season: number;
  throughWeek: number;
  limits: string[];
  /** Heading level offset: the passing view nests these under an h2, the team page under its section h2. */
  headingLevel?: 3 | 4;
  /** Published default grouping per family (front-office#358). Without it, the grid and the lanes. */
  defaults?: Partial<Record<DeterrenceFamily, DefaultView>> | null;
}

type Selected = { family: DeterrenceFamily; view: DeterrenceViewId; id: string } | null;

function Bar({ f, max, orientation }: { f: DeterrenceFigure; max: number; orientation: 'h' | 'v' }) {
  if (f.tier === 'hidden' || f.value === null) return null;
  return <DivergingBar value={f.value} max={max} muted={f.tier === 'early_read'} orientation={orientation} />;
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

const cellClasses = (f: DeterrenceFigure, selected: boolean): string => laneCellClasses(f.tier, selected);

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
          const isSel = selected?.view === 'pass_grid' && selected.id === id;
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
              onClick={() => onSelect(isSel ? null : { family: 'pass', view: 'pass_grid', id })}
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

function RunLaneChart({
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
  const max = scaleMax(lanes, stat);
  const items: LaneChartItem[] = lanes.map((c) => {
    const f = c[stat];
    return {
      id: c.id,
      label: cellLabel(c.id),
      tier: f.tier,
      title: figureTooltip('run', c.id, stat, f),
      srText: figureSentence('run', c.id, stat, f),
      bar: <Bar f={f} max={max} orientation="v" />,
      figure: <FigureText f={f} stat={stat} />,
      footer: (
        <>
          <TierNote f={f} />
          <span className="text-[11px] text-slate-400">{c.plays} runs</span>
        </>
      ),
    };
  });
  return (
    <LaneChart
      order={RUN_LANE_ORDER}
      items={items}
      selectedId={selected?.view === 'run_lanes' ? selected.id : null}
      onSelect={(id) => onSelect(id ? { family: 'run', view: 'run_lanes', id } : null)}
      testId="deterrence-run-lanes"
      laneTestId="deterrence-run-lane"
    />
  );
}

/** Bars for a coarser grouping (2 or 3 categories), one button per category. */
function GroupChart({
  family,
  view,
  cells,
  stat,
  selected,
  onSelect,
}: {
  family: DeterrenceFamily;
  view: CoarseViewId;
  cells: GroupCell[];
  stat: DeterrenceStat;
  selected: Selected;
  onSelect: (s: Selected) => void;
}) {
  const byId = new Map(cells.map((c) => [c.id, c]));
  const order = COARSE_ORDER[view];
  const max = scaleMax(cells, stat);
  const unit = family === 'pass' ? 'passes' : 'runs';
  return (
    <div className="rounded-lg border border-emerald-900/60 bg-emerald-950/20 p-2" data-testid="deterrence-group-chart" data-view={view}>
      <div
        className={`grid gap-1 ${order.length === 3 ? 'grid-cols-3' : 'grid-cols-2'}`}
        role="group"
        aria-label={`${family === 'pass' ? 'Passes' : 'Runs'} by ${VIEW_LABEL[view].toLowerCase()}`}
      >
        {order.map((id) => {
          const c = byId.get(id);
          if (!c) return <div key={id} />;
          const f = c[stat];
          const isSel = selected?.view === view && selected.id === id;
          return (
            <button
              key={id}
              type="button"
              className={`${cellClasses(f, isSel)} min-h-[5.5rem]`}
              title={figureTooltip(family, id, stat, f)}
              aria-pressed={isSel}
              data-testid="deterrence-group-cell"
              data-cell={id}
              data-tier={f.tier}
              onClick={() => onSelect(isSel ? null : { family, view, id })}
            >
              <span className="relative z-10 text-[11px] text-slate-400">{cellLabel(id)}</span>
              <span className="sr-only">{figureSentence(family, id, stat, f)}</span>
              <span className="relative z-10">
                <FigureText f={f} stat={stat} />
              </span>
              <span className="relative z-10 flex flex-col items-center">
                <TierNote f={f} />
                <span className="text-[11px] text-slate-400">
                  {c.plays} {unit}
                </span>
              </span>
              <span className="absolute inset-x-2 bottom-1 h-1.5" aria-hidden="true">
                <span className="absolute inset-y-0 left-1/2 w-px bg-slate-500" />
                <Bar f={f} max={max} orientation="h" />
              </span>
            </button>
          );
        })}
      </div>
    </div>
  );
}

/** Grouping switch for one family; the detail view (grid or lanes) is the last option. */
function ViewSwitch({
  family,
  view,
  onChange,
  teamCode,
}: {
  family: DeterrenceFamily;
  view: DeterrenceViewId;
  onChange: (v: DeterrenceViewId) => void;
  teamCode: string;
}) {
  return (
    <div className="flex flex-wrap items-center gap-1.5" role="group" aria-label={`${family === 'pass' ? 'Pass' : 'Run'} grouping`} data-testid={`deterrence-views-${family}`}>
      {FAMILY_VIEWS[family].map((v) => (
        <button
          key={`${teamCode}-${v}`}
          type="button"
          aria-pressed={view === v}
          data-testid={`deterrence-view-${v}`}
          onClick={() => onChange(v)}
          className={`rounded-md border px-2 py-0.5 text-[11px] font-medium ${
            view === v ? 'border-indigo-400 bg-indigo-500/15 text-slate-100' : 'border-slate-700 text-slate-300 hover:border-slate-500'
          }`}
        >
          {VIEW_LABEL[v]}
        </button>
      ))}
    </div>
  );
}

/** Contest over every charted pass (or designed run): one success-rate and one EPA figure. */
function PooledLine({ family, pooled }: { family: DeterrenceFamily; pooled: PooledContest | undefined }) {
  if (!pooled) return null;
  const shown = (['success_rate', 'epa_per_play'] as const).filter((s) => pooled[s] && pooled[s].tier !== 'hidden' && pooled[s].value !== null);
  return (
    <div className="rounded-md border border-slate-800 p-2 text-xs text-slate-300" data-testid={`deterrence-pooled-${family}`}>
      <p className="font-semibold text-slate-200">
        All {family === 'pass' ? 'charted passes' : 'designed runs'} together ({pooled.plays} plays)
      </p>
      {shown.length ? (
        <ul className="mt-1 space-y-0.5">
          {shown.map((s) => {
            const f = pooled[s];
            return (
              <li key={s} data-tier={f.tier} title={figureTooltip(family, 'all', s, f)}>
                <FigureText f={f} stat={s} /> {STAT_LABEL[s].toLowerCase()}
                {f.tier === 'ranked' && f.percentile !== null ? `, ${ordinal(f.percentile)} percentile` : ''}
                {f.tier === 'early_read' ? ', early read' : ''}. <span className="text-slate-400">{figureSentence(family, 'all', s, f)}</span>
              </li>
            );
          })}
        </ul>
      ) : (
        <p className="mt-1 text-slate-400">No reliable read on contest over all {family === 'pass' ? 'passes' : 'runs'} yet.</p>
      )}
    </div>
  );
}

function DetailPanel({ family, cell, stat }: { family: DeterrenceFamily; cell: PassCell | RunLane | GroupCell; stat: DeterrenceStat }) {
  return (
    <div className="rounded-lg border border-slate-700 bg-surface/60 p-3 text-sm" data-testid="deterrence-detail" aria-live="polite">
      <p className="font-semibold text-slate-100">
        {cellLabel(cell.id)} {family === 'pass' ? 'passes' : 'runs'} against this defense ({cell.plays} plays)
      </p>
      <table className="mt-2 w-full text-xs">
        <thead>
          <tr className="text-left text-slate-400">
            <th scope="col" className="py-1 pr-2 font-semibold">Figure</th>
            <th scope="col" className="py-1 pr-2 text-right font-semibold">Against this defense</th>
            <th scope="col" className="py-1 pr-2 text-right font-semibold">Same offenses vs others</th>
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

export function DefenceDeterrencePanel({ team, season, throughWeek, limits, headingLevel = 3, defaults = null }: DefenceDeterrencePanelProps) {
  const [stat, setStat] = useState<DeterrenceStat>('deterrence');
  const [selected, setSelected] = useState<Selected>(null);
  const hasViews = Boolean(team.views);
  const [passView, setPassView] = useState<DeterrenceViewId>(hasViews ? defaultViewFor(defaults, 'pass') : 'pass_grid');
  const [runView, setRunView] = useState<DeterrenceViewId>(hasViews ? defaultViewFor(defaults, 'run') : 'run_lanes');
  const H = (headingLevel === 3 ? 'h3' : 'h4') as 'h3' | 'h4';
  const selectedCell = useMemo(() => {
    if (!selected) return null;
    return viewCells(team, selected.view).find((c) => c.id === selected.id) ?? null;
  }, [selected, team]);
  const changeView = (family: DeterrenceFamily, v: DeterrenceViewId) => {
    if (family === 'pass') setPassView(v);
    else setRunView(v);
    if (selected?.family === family) setSelected(null);
  };
  const noMajority = (family: DeterrenceFamily, view: DeterrenceViewId) => {
    const d = defaults?.[family];
    return d && d.view === view && !d.majority_shown ? (
      <p className="text-[11px] italic text-slate-400" data-testid={`deterrence-no-majority-${family}`}>
        No grouping has most of its figures past the reliability bar yet this season; this one shows the most.
      </p>
    ) : null;
  };
  const body = (family: DeterrenceFamily, view: DeterrenceViewId) => {
    if (view === 'pass_grid') return <PassGrid cells={team.pass_grid} stat={stat} selected={selected} onSelect={setSelected} />;
    if (view === 'run_lanes') return <RunLaneChart lanes={team.run_lanes} stat={stat} selected={selected} onSelect={setSelected} />;
    return isCoarseView(view) ? (
      <GroupChart family={family} view={view} cells={viewCells(team, view)} stat={stat} selected={selected} onSelect={setSelected} />
    ) : null;
  };
  const statSentence = (family: DeterrenceFamily, view: DeterrenceViewId) =>
    stat === 'deterrence'
      ? headlineSentence(team, family, view)
      : `${STAT_LABEL[stat]} by ${view === 'pass_grid' ? 'cell' : view === 'run_lanes' ? 'lane' : 'group'}, against this defense compared with the same offenses against other defenses.`;

  return (
    <div className="space-y-4" data-testid="deterrence-panel" data-team={team.team}>
      <p className="text-xs text-slate-400">
        {season} season through week {throughWeek}: {team.games} games, {team.pass_plays} charted passes and {team.run_plays} designed
        runs against this defense.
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
            Passes
          </H>
          {hasViews ? <ViewSwitch family="pass" view={passView} onChange={(v) => changeView('pass', v)} teamCode={team.team} /> : null}
          {noMajority('pass', passView)}
          <p className="text-sm text-slate-300" data-testid="deterrence-pass-sentence">
            {statSentence('pass', passView)}
          </p>
          {body('pass', passView)}
          <PooledLine family="pass" pooled={team.pooled_contest?.pass} />
        </section>
        <section aria-labelledby={`deter-run-${team.team}`} className="space-y-2">
          <H id={`deter-run-${team.team}`} className="text-sm font-semibold text-slate-100">
            Runs
          </H>
          {hasViews ? <ViewSwitch family="run" view={runView} onChange={(v) => changeView('run', v)} teamCode={team.team} /> : null}
          {noMajority('run', runView)}
          <p className="text-sm text-slate-300" data-testid="deterrence-run-sentence">
            {statSentence('run', runView)}
          </p>
          {body('run', runView)}
          <PooledLine family="run" pooled={team.pooled_contest?.run} />
        </section>
      </div>
      {selected && selectedCell ? <DetailPanel family={selected.family} cell={selectedCell} stat={stat} /> : null}
      <div className="text-xs text-slate-400" data-testid="deterrence-legend">
        <p>
          <span aria-hidden="true">▲ </span>
          <span className="inline-block h-2 w-4 rounded-sm bg-amber-500 align-middle" style={{ backgroundImage: HATCH }} aria-hidden="true" />{' '}
          above what the same offenses did against other defenses ·{' '}
          <span aria-hidden="true">▼ </span>
          <span className="inline-block h-2 w-4 rounded-sm bg-sky-500 align-middle" aria-hidden="true" /> below · grayed with a dashed
          border: early read, unranked · dotted: hidden, below the reliability bar. Select a cell, lane or group for the detail, with the
          interval and z-score. Direction, depth and inside-or-outside groupings hold more plays per figure than the grid and the seven
          lanes, so more of them pass the reliability bars early in the season.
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
