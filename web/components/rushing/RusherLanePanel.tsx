'use client';

/**
 * Run direction chart for one rusher (front-office#340, NF-2): the shared seven-lane chart
 * (components/lanes/LaneChart, from #339) with carries, yards per carry, success rate and EPA
 * per carry by lane, each against the league figure for the same lane.
 *
 * Never colour alone: every shown difference has a signed number, a ▲/▼ glyph and a bar whose
 * side (and, above the league, a hatch) gives the direction. Lanes below the reliability
 * minimum are greyed (dotted border) and labelled with their carries; early reads are greyed
 * (dashed border) and labelled. The percentile is shown for ranked figures; the z-score only
 * in the tooltip and the detail table.
 */
import React, { useMemo, useState } from 'react';
import { DivergingBar, HATCH, LaneChart, type LaneChartItem } from '@/components/lanes/LaneChart';
import {
  RUN_LANE_ORDER,
  RUSH_LABEL,
  RUSH_STATS,
  belowMinimumLabel,
  carriesSentence,
  cellLabel,
  differenceMax,
  directionGlyph,
  formatDifference,
  formatValue,
  laneSentence,
  laneTooltip,
  ordinal,
  tierLabel,
  type RushFigure,
  type RushLane,
  type RushStat,
  type RushView,
  type RusherFile,
} from '@/lib/rusherLanes';

const VIEWS: RushView[] = ['carries', ...RUSH_STATS];

function FigureText({ f, stat }: { f: RushFigure; stat: RushStat }) {
  if (f.tier === 'hidden' || f.value === null || f.difference === null) {
    return <span className="text-[11px] leading-tight text-slate-400">Below the minimum</span>;
  }
  return (
    <span className={`flex flex-col items-center font-mono ${f.tier === 'early_read' ? 'text-slate-300' : 'text-slate-100'}`}>
      <span className="text-sm font-bold">{formatValue(f.value, stat)}</span>
      <span className="text-[11px]">
        <span aria-hidden="true">{directionGlyph(f.difference)} </span>
        {formatDifference(f.difference, stat)}
      </span>
    </span>
  );
}

function TierNote({ f }: { f: RushFigure }) {
  if (f.tier === 'ranked' && f.percentile !== null) return <span className="text-[11px] text-slate-300">{ordinal(f.percentile)} pct.</span>;
  if (f.tier === 'early_read') return <span className="text-[11px] italic text-slate-400">Early read</span>;
  return null;
}

function laneItem(lane: RushLane, view: RushView, max: number, leagueShare: number | null, leagueFig: number | null): LaneChartItem {
  if (view === 'carries') {
    const diff = leagueShare === null || lane.share === null ? null : lane.share - leagueShare;
    return {
      id: lane.id,
      label: cellLabel(lane.id),
      // Carries are counts, not rates: shown for every lane, styled as ranked.
      tier: 'ranked',
      title: `${cellLabel(lane.id)}: ${lane.carries} carries, ${(lane.share ?? 0).toFixed(1)}% of his laned carries${
        leagueShare === null ? '' : `; league ${leagueShare.toFixed(1)}%`
      }`,
      srText: `${lane.carries} carries, ${(lane.share ?? 0).toFixed(1)}% of his laned carries${leagueShare === null ? '' : `, league ${leagueShare.toFixed(1)}%`}.`,
      bar: diff === null ? null : <DivergingBar value={diff} max={max} muted={false} orientation="v" />,
      figure: (
        <span className="flex flex-col items-center font-mono text-slate-100">
          <span className="text-sm font-bold">{lane.carries}</span>
          <span className="text-[11px]">{(lane.share ?? 0).toFixed(1)}%</span>
        </span>
      ),
      footer:
        diff === null ? null : (
          <span className="text-[11px] text-slate-400">
            <span aria-hidden="true">{directionGlyph(diff)} </span>
            {formatDifference(diff, 'carries')}
          </span>
        ),
    };
  }
  const f = lane[view];
  const shown = f.tier !== 'hidden' && f.difference !== null;
  return {
    id: lane.id,
    label: cellLabel(lane.id),
    tier: f.tier,
    title: laneTooltip(lane.id, view, f),
    srText: laneSentence(lane.id, view, f),
    bar: shown ? <DivergingBar value={f.difference as number} max={max} muted={f.tier === 'early_read'} orientation="v" /> : null,
    figure: <FigureText f={f} stat={view} />,
    footer: (
      <>
        <TierNote f={f} />
        <span className="text-[11px] text-slate-400">{lane.carries} car.</span>
        {leagueFig !== null ? <span className="text-[11px] text-slate-400">Lg {formatValue(leagueFig, view)}</span> : null}
      </>
    ),
  };
}

function LaneDetail({ lane, file, view }: { lane: RushLane; file: RusherFile; view: RushView }) {
  const lg = file.league.lanes.find((l) => l.id === lane.id);
  return (
    <div className="rounded-lg border border-slate-700 bg-surface/60 p-3 text-sm" data-testid="rush-lane-detail" aria-live="polite">
      <p className="font-semibold text-slate-100">
        {cellLabel(lane.id)}: {lane.carries} carries ({(lane.share ?? 0).toFixed(1)}% of his laned carries
        {lg ? `; league ${lg.share.toFixed(1)}%` : ''})
      </p>
      <div className="overflow-x-auto">
        <table className="mt-2 w-full text-xs">
          <thead>
            <tr className="text-left text-slate-400">
              <th scope="col" className="py-1 pr-2 font-semibold">Figure</th>
              <th scope="col" className="py-1 pr-2 text-right font-semibold">Rusher</th>
              <th scope="col" className="py-1 pr-2 text-right font-semibold">League</th>
              <th scope="col" className="py-1 pr-2 text-right font-semibold">Difference</th>
              <th scope="col" className="py-1 pr-2 text-right font-semibold">Percentile</th>
              <th scope="col" className="py-1 text-right font-semibold">z-score</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-800/60 text-slate-200">
            {RUSH_STATS.map((s) => {
              const f = lane[s];
              const shown = f.tier !== 'hidden' && f.value !== null;
              return (
                <tr key={s} data-tier={f.tier} className={s === view ? 'font-semibold' : ''}>
                  <th scope="row" className="py-1 pr-2 text-left font-normal">
                    {RUSH_LABEL[s]}
                    <span className="block text-[11px] text-slate-400">{tierLabel(f)}</span>
                  </th>
                  <td className="py-1 pr-2 text-right font-mono">{shown ? formatValue(f.value as number, s) : '—'}</td>
                  <td className="py-1 pr-2 text-right font-mono">{f.league !== null ? formatValue(f.league, s) : '—'}</td>
                  <td className="py-1 pr-2 text-right font-mono">{shown && f.difference !== null ? formatDifference(f.difference, s) : '—'}</td>
                  <td className="py-1 pr-2 text-right font-mono">{f.tier === 'ranked' && f.percentile !== null ? ordinal(f.percentile) : '—'}</td>
                  <td className="py-1 text-right font-mono">{f.tier === 'ranked' && f.z !== null ? f.z.toFixed(2) : '—'}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
      <p className="mt-2 text-xs text-slate-300">{view === 'carries' ? carriesSentence(lane, lg) : laneSentence(lane.id, view, lane[view])}</p>
    </div>
  );
}

export interface RusherLanePanelProps {
  file: RusherFile;
  /** Compact: the 480px player panel (shorter legend). */
  compact?: boolean;
}

export function RusherLanePanel({ file, compact = false }: RusherLanePanelProps) {
  const [view, setView] = useState<RushView>('carries');
  const [selected, setSelected] = useState<string | null>(null);
  const max = differenceMax(file.lanes, view, file.league.lanes);
  const items = useMemo(
    () =>
      file.lanes.map((l) => {
        const lg = file.league.lanes.find((x) => x.id === l.id);
        return laneItem(l, view, max, lg ? lg.share : null, lg && view !== 'carries' ? lg[view] : null);
      }),
    [file, view, max],
  );
  const selectedLane = selected ? file.lanes.find((l) => l.id === selected) ?? null : null;
  const anyShown = view !== 'carries' && file.lanes.some((l) => l[view].tier !== 'hidden');
  const ov = file.overall;

  return (
    <div className="space-y-3" data-testid="rush-lane-panel" data-player={file.player_id}>
      <p className="text-xs text-slate-400">
        {file.season} season through week {file.through_week}: {file.carries} designed carries
        {file.carries_without_lane > 0 ? `, ${file.carries_without_lane} with no recorded lane` : ''}.
      </p>
      <div className="flex flex-wrap items-center gap-2" role="group" aria-label="Figure shown">
        {VIEWS.map((v) => (
          <button
            key={v}
            type="button"
            aria-pressed={view === v}
            data-testid={`rush-stat-${v}`}
            onClick={() => setView(v)}
            className={`rounded-md border px-2.5 py-1 text-xs font-medium ${
              view === v ? 'border-indigo-400 bg-indigo-500/15 text-slate-100' : 'border-slate-700 text-slate-300 hover:border-slate-500'
            }`}
          >
            {RUSH_LABEL[v]}
          </button>
        ))}
      </div>
      <p className="text-sm text-slate-300" data-testid="rush-sentence">
        {view === 'carries'
          ? 'Carries by lane and their share of his laned carries; the bar and the signed figure compare the share with the league share.'
          : anyShown
            ? `${RUSH_LABEL[view]} by lane, against the league figure for the same lane.`
            : `No lane has enough carries for a reliable ${RUSH_LABEL[view].toLowerCase()} yet; the league figure is shown for each lane.`}
      </p>
      <LaneChart
        order={RUN_LANE_ORDER}
        items={items}
        selectedId={selected}
        onSelect={setSelected}
        testId="rush-lanes"
        laneTestId="rush-lane"
        ariaLabel="Run lanes from left end to right end"
      />
      {selectedLane ? <LaneDetail lane={selectedLane} file={file} view={view} /> : null}
      {view !== 'carries' ? (
        <p className="text-xs text-slate-300" data-testid="rush-overall" data-tier={ov[view].tier}>
          All seven lanes ({ov.carries} carries):{' '}
          {ov[view].tier !== 'hidden' && ov[view].value !== null && ov[view].difference !== null
            ? `${formatValue(ov[view].value as number, view)} (${formatDifference(ov[view].difference as number, view)} against the league ${
                ov[view].league !== null ? formatValue(ov[view].league as number, view) : ''
              })${ov[view].tier === 'early_read' ? ', early read' : ''}`
            : `${belowMinimumLabel(ov[view])}; league ${ov[view].league !== null ? formatValue(ov[view].league as number, view) : '—'}`}
        </p>
      ) : null}
      <div className="text-xs text-slate-400" data-testid="rush-legend">
        <p>
          <span aria-hidden="true">▲ </span>
          <span className="inline-block h-2 w-4 rounded-sm bg-amber-500 align-middle" style={{ backgroundImage: HATCH }} aria-hidden="true" />{' '}
          above the league in the same lane · <span aria-hidden="true">▼ </span>
          <span className="inline-block h-2 w-4 rounded-sm bg-sky-500 align-middle" aria-hidden="true" /> below · dashed border: early read,
          unranked · dotted border and grey: below the minimum carries, figure withheld.
          {compact ? '' : ' Select a lane for the detail, with the percentile and z-score.'}
        </p>
        <ul className="mt-2 list-disc space-y-0.5 pl-4" data-testid="rush-limits">
          {file.limits.map((l) => (
            <li key={l}>{l}</li>
          ))}
        </ul>
      </div>
    </div>
  );
}

export default RusherLanePanel;
