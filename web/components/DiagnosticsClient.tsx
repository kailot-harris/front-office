'use client';

import React, { useRef, useState } from 'react';
import { CalibrationBin, ModelDiagnostics, ResidualBucket } from '@/lib/types';
import Link from 'next/link';
import { Target, TrendingUp, BarChart2, ChevronDown, Grid2x2, Download } from 'lucide-react';
import { seasonEndYearLabel } from '@/lib/season';
import { exportSvgAsPng } from '@/lib/exportSvgAsPng';
import { exportToCsv } from '@/lib/exportToCsv';
import { ClassificationPanel } from '@/components/ClassificationPanel';
import { MethodologyLink } from '@/components/MethodologyNotes';

type FilledBin = CalibrationBin & { meanPredictedProb: number; empiricalWinRate: number };

/**
 * Calibration plot geometry. The axes run 0-100% over a 320-unit square whose
 * origin is (40, 360) in a 400x400 viewBox, and every mark on the chart --
 * grid line, tick label, diagonal, bin point -- is placed through these two
 * functions so nothing can drift out of register with the data.
 */
const CALIB_TICKS = [0, 0.2, 0.4, 0.6, 0.8, 1] as const;
const calibX = (v: number) => 40 + v * 320;
const calibY = (v: number) => 360 - v * 320;
const tickLabel = (v: number) => `${Math.round(v * 100)}%`;

/**
 * Where a game's replay lives: the shared game detail panel on the matchups page,
 * opened on its Game flow tab (MatchupsClient opens the panel from ?game=, GamePanel
 * reads ?section=flow). A game the model logged before ESPN event ids were recorded
 * has no id and so is listed without a link rather than linked nowhere.
 */
export const residualGameHref = (gameId: string): string =>
  `/matchups?game=${encodeURIComponent(gameId)}&section=flow`;

const bucketPanelId = (bucket: string) => `residual-games-${bucket.replace(/[^a-z0-9]+/gi, '-')}`;

const signedResidual = (value: number) => `${value > 0 ? '+' : ''}${value.toFixed(2)}`;

/**
 * One bar of the residual distribution. The bar is a disclosure: opening it
 * lists the games behind the bucket, largest miss first, each linking through
 * to its replay. A bucket with no games published (an older diagnostics file,
 * or simply an empty bucket) stays a plain bar rather than an empty dropdown.
 */
const ResidualBar: React.FC<{ item: ResidualBucket; maxCount: number }> = ({ item, maxCount }) => {
  const [open, setOpen] = useState(false);
  const games = item.topGames ?? [];
  const widthPct = Math.max(5, (item.count / Math.max(1, maxCount)) * 100);
  const panelId = bucketPanelId(item.bucket);

  const summary = (
    <>
      <div className="flex items-center justify-between text-xs">
        <span className="flex items-center gap-1 font-semibold text-slate-300">
          {games.length > 0 && (
            <ChevronDown
              className={`w-3.5 h-3.5 text-slate-500 transition-transform ${open ? 'rotate-180' : ''}`}
              aria-hidden="true"
            />
          )}
          {item.bucket}
        </span>
        <span className="text-slate-400 font-mono">
          {item.count} games ({item.label})
        </span>
      </div>
      <div className="w-full h-3 bg-surface rounded-full overflow-hidden border border-slate-800">
        <div
          className="h-full bg-gradient-to-r from-indigo-500 to-amber-500 rounded-full"
          style={{ width: `${widthPct}%` }}
        />
      </div>
    </>
  );

  if (games.length === 0) {
    return <div className="space-y-1">{summary}</div>;
  }

  return (
    <div className="space-y-1">
      <button
        type="button"
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
        aria-controls={panelId}
        className="w-full space-y-1 text-left rounded-md focus:outline-none focus-visible:ring-2 focus-visible:ring-indigo-400"
      >
        {summary}
      </button>
      {open && (
        <div id={panelId} className="bg-surface border border-slate-800 rounded-lg p-2 space-y-1">
          <p className="text-[10px] uppercase tracking-wide text-slate-500 px-1">
            {`Largest ${games.length} of ${item.count} misses in this bucket`}
          </p>
          {games.map((game) => {
            const line = (
              <>
                <span className="text-slate-200 font-semibold">
                  {game.awayTeam} @ {game.homeTeam}
                </span>
                <span className="text-slate-500">{game.date}</span>
                <span className="ml-auto text-slate-400 font-mono">
                  {`${Math.round(game.predictedHomeWinProb * 100)}% ${game.homeTeam} · ${game.actualWinner} won · ${signedResidual(game.residual)}`}
                </span>
              </>
            );
            const key = `${game.gameId ?? game.date}-${game.homeTeam}`;
            return game.gameId ? (
              <Link
                key={key}
                href={residualGameHref(game.gameId)}
                className="flex flex-wrap items-center gap-x-2 rounded-md px-1 py-1 text-xs hover:bg-surface-raised focus:outline-none focus-visible:ring-2 focus-visible:ring-indigo-400"
              >
                {line}
              </Link>
            ) : (
              <div
                key={key}
                className="flex flex-wrap items-center gap-x-2 px-1 py-1 text-xs"
                title="Logged before this game had an event id, so it has no replay to open"
              >
                {line}
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
};

/** A bin with no games has no figures to draw or export. */
const isFilledBin = (bin: CalibrationBin): bin is FilledBin =>
  bin.count > 0 && bin.meanPredictedProb !== null && bin.empiricalWinRate !== null;

interface DiagnosticsClientProps {
  diagnostics: ModelDiagnostics;
}

export const DiagnosticsClient: React.FC<DiagnosticsClientProps> = ({ diagnostics }) => {
  const maxResidualCount = Math.max(...diagnostics.residualDistribution.map((d) => d.count));
  const calibrationCardRef = useRef<HTMLDivElement | null>(null);
  const filledBins = diagnostics.calibration.filter(isFilledBin);

  const handleExportCalibrationPng = () => {
    if (calibrationCardRef.current) {
      exportSvgAsPng(calibrationCardRef.current, 'model-calibration-curve');
    }
  };

  const handleExportCalibrationCsv = () => {
    exportToCsv(
      filledBins as unknown as Record<string, unknown>[],
      [
        { key: 'bin', label: 'Probability Bin' },
        { key: 'count', label: 'Sample N' },
        { key: 'meanPredictedProb', label: 'Mean Forecast' },
        { key: 'empiricalWinRate', label: 'Empirical Win %' },
      ],
      'model-calibration-bins'
    );
  };

  const backtest = diagnostics.historicalBacktest;
  const rowCounts = diagnostics.rowCounts;
  const cadenceSplit =
    diagnostics.cadenceSplit?.gameDay && diagnostics.cadenceSplit.gameDay.games > 0
      ? diagnostics.cadenceSplit
      : null;
  // Same report the ClassificationPanel at the foot of the page renders, so the
  // card and the panel can never disagree about the same four counts.
  const classification = diagnostics.genuineForecast?.classification ?? diagnostics.classification;
  const matrix = classification?.matrix ?? null;
  const matrixGames = classification?.games ?? 0;

  return (
    <div className="space-y-8">
      {/* Provenance note: the cards/chart below are driven by genuine
          pre-game forecasts only, not the hindsight-seeded historical
          backtest rows. See accuracy_governance.R's log_source split. */}
      {rowCounts && (
        <div className="bg-surface-raised/40 border border-slate-800 rounded-xl px-4 py-3 text-xs text-slate-400 flex flex-wrap items-center gap-x-6 gap-y-1">
          <span>
            <span className="text-slate-200 font-semibold">{rowCounts.genuinePregame.toLocaleString()}</span>{' '}
            genuine pre-game forecasts drive the figures below.
          </span>
          <MethodologyLink href="/diagnostics/methodology/" />
        </div>
      )}

      {/* Top Headline Accuracy & Scoring Metrics */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        {/* One summary in place of the old accuracy / Brier / log-loss cards. */}
        <div
          className="sm:col-span-2 lg:col-span-3 bg-surface-raised/60 border border-slate-800 rounded-xl p-5 space-y-2"
          data-testid="diagnostics-summary"
        >
          <h2 className="text-sm font-semibold text-slate-200">The record in one line</h2>
          <p className="text-slate-300">
            Picked the winner in{' '}
            <span className="font-semibold text-white">{(diagnostics.overallAccuracy * 100).toFixed(1)}%</span> of{' '}
            {diagnostics.totalResolvedGames.toLocaleString()} graded pre-game forecasts (Brier score{' '}
            {diagnostics.brierScore.toFixed(3)}, where 0.25 is a coin flip).
          </p>
          {cadenceSplit && cadenceSplit.gameDay && (
            <div
              className="pt-2 border-t border-slate-800/80 space-y-1.5 text-xs text-slate-400"
              data-testid="diagnostics-cadence-split"
            >
              <p>
                Logging cadence switched to game-day on{' '}
                <span className="text-slate-200 font-mono">{cadenceSplit.cutoverDate}</span>; pre- and post-cutover
                accuracy are not like-for-like.
              </p>
              <div className="flex flex-wrap gap-x-6 gap-y-1 font-mono tabular-nums">
                {cadenceSplit.weekly && cadenceSplit.weekly.games > 0 && (
                  <span>
                    <span className="text-slate-300">Weekly cadence (before {cadenceSplit.cutoverDate}):</span>{' '}
                    <span className="text-white font-semibold">
                      {(cadenceSplit.weekly.overallAccuracy * 100).toFixed(1)}%
                    </span>{' '}
                    ({cadenceSplit.weekly.games.toLocaleString()} games · Brier{' '}
                    {cadenceSplit.weekly.brierScore.toFixed(3)})
                  </span>
                )}
                <span>
                  <span className="text-slate-300">Game-day cadence (from {cadenceSplit.cutoverDate}):</span>{' '}
                  <span className="text-white font-semibold">
                    {(cadenceSplit.gameDay.overallAccuracy * 100).toFixed(1)}%
                  </span>{' '}
                  ({cadenceSplit.gameDay.games.toLocaleString()} games · Brier{' '}
                  {cadenceSplit.gameDay.brierScore.toFixed(3)})
                </span>
              </div>
            </div>
          )}
        </div>

        {/* Fourth card: the same confusion matrix the panel at the foot of the
            page breaks down, reduced to its four counts. Sized to the siblings
            -- one header row, a body the height of their 3xl figure, one
            caption line -- so the row of cards still reads as one block. */}
        <div className="bg-surface-raised/60 border border-slate-800 rounded-xl p-5">
          <div className="flex items-center justify-between text-slate-400 text-xs font-semibold uppercase tracking-wider mb-2">
            <span>Forecast Confusion Matrix</span>
            <Grid2x2 className="w-4 h-4 text-blue-400" />
          </div>
          {matrix ? (
            <>
              <div
                className="grid grid-cols-[auto_1fr_1fr] items-center gap-x-2 text-center"
                role="img"
                aria-label={`Confusion matrix over ${matrixGames.toLocaleString()} graded games: ${matrix.tp} home-team forecasts the home team won, ${matrix.fp} home-team forecasts the away team won, ${matrix.fn} away-team forecasts the home team won, ${matrix.tn} away-team forecasts the away team won`}
              >
                <span aria-hidden="true" />
                <span className="text-[9px] uppercase tracking-wide text-slate-500">Home won</span>
                <span className="text-[9px] uppercase tracking-wide text-slate-500">Away won</span>

                <span className="text-[9px] uppercase tracking-wide text-slate-500 text-right leading-tight">
                  Called
                  <br />
                  home
                </span>
                <span className="text-2xl font-extrabold tabular-nums text-emerald-400">{matrix.tp}</span>
                <span className="text-2xl font-extrabold tabular-nums text-slate-500">{matrix.fp}</span>

                <span className="text-[9px] uppercase tracking-wide text-slate-500 text-right leading-tight">
                  Called
                  <br />
                  away
                </span>
                <span className="text-2xl font-extrabold tabular-nums text-slate-500">{matrix.fn}</span>
                <span className="text-2xl font-extrabold tabular-nums text-emerald-400">{matrix.tn}</span>
              </div>
            </>
          ) : (
            <p className="text-sm text-slate-400">
              No graded forecasts yet, so there is nothing to classify.
            </p>
          )}
        </div>
      </div>

      {/* Model Calibration Curve & Reliability Diagram */}
      <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-6 space-y-6">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h2 className="text-xl font-bold text-white flex items-center gap-2">
              <Target className="w-5 h-5 text-indigo-400" />
              <span>Probability Calibration Curve (Reliability Diagram)</span>
            </h2>
            <p className="text-xs text-slate-400 mt-1">
              Validating whether forecasts of 70% win probability win exactly 70% of the time in empirical data.
            </p>
          </div>
          <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={handleExportCalibrationPng}
            title="Export chart as PNG"
            aria-label="Chart PNG: export the calibration chart"
            className="inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg border border-slate-800 text-xs text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
          >
            <Download className="w-3.5 h-3.5" />
            <span>Chart PNG</span>
          </button>
          <button
            type="button"
            onClick={handleExportCalibrationCsv}
            title="Export table as CSV"
            aria-label="Table CSV: export the calibration table"
            className="inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg border border-slate-800 text-xs text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
          >
            <Download className="w-3.5 h-3.5" />
            <span>Table CSV</span>
          </button>
          </div>
        </div>

        {/* Visual Calibration Curve Grid */}
        <div className="grid grid-cols-1 lg:grid-cols-2 gap-8 items-center">
          {/* SVG Calibration Chart */}
          <div className="bg-surface p-6 rounded-xl border border-slate-800">
            <div ref={calibrationCardRef}>
            <div className="mb-3">
              <h3 className="text-xs font-bold text-white">
                Probability Calibration Curve (Reliability Diagram)
              </h3>
              <p className="text-[11px] text-slate-400 mt-1">
                Validating whether forecasts of 70% win probability win exactly 70% of the time in empirical data.
              </p>
            </div>
            <div className="relative w-full aspect-square max-w-[420px] mx-auto">
              <svg
                viewBox="0 0 400 400"
                className="w-full h-full overflow-visible"
                role="img"
                aria-label={`Probability calibration curve comparing predicted win probability against empirical win rate across ${diagnostics.calibration.length} probability bins (${diagnostics.totalResolvedGames.toLocaleString()} resolved games)`}
              >
                {/* Grid lines, at the same values as the tick labels below */}
                {CALIB_TICKS.filter((v) => v > 0 && v < 1).map((v) => (
                  <React.Fragment key={v}>
                    <line className="stroke-slate-700"
                      x1="40"
                      y1={calibY(v)}
                      x2="360"
                      y2={calibY(v)}
                      strokeDasharray="4 4"
                      strokeWidth="1"
                    />
                    <line className="stroke-slate-700"
                      x1={calibX(v)}
                      y1="40"
                      x2={calibX(v)}
                      y2="360"
                      strokeDasharray="4 4"
                      strokeWidth="1"
                    />
                  </React.Fragment>
                ))}

                {/* Tick labels. Every 20 points on both axes, so a bin can be
                    read off the chart (the 70-80% band sits between the 60%
                    and 80% marks) without going to the table below. */}
                {CALIB_TICKS.map((v) => (
                  <React.Fragment key={`tick-${v}`}>
                    <line className="stroke-slate-500" x1={calibX(v)} y1="360" x2={calibX(v)} y2="365" strokeWidth="1.5" />
                    <text className="fill-slate-400" x={calibX(v)} y="378" textAnchor="middle" fontSize="11" fontWeight="600">
                      {tickLabel(v)}
                    </text>
                    <line className="stroke-slate-500" x1="35" y1={calibY(v)} x2="40" y2={calibY(v)} strokeWidth="1.5" />
                    <text className="fill-slate-400" x="31" y={calibY(v) + 4} textAnchor="end" fontSize="11" fontWeight="600">
                      {tickLabel(v)}
                    </text>
                  </React.Fragment>
                ))}

                {/* Axes */}
                <line className="stroke-slate-500" x1="40" y1="360" x2="360" y2="360" strokeWidth="2" />
                <line className="stroke-slate-500" x1="40" y1="40" x2="40" y2="360" strokeWidth="2" />

                {/* Perfect Calibration diagonal (y = x) */}
                <line className="stroke-slate-400"
                  x1="40"
                  y1="360"
                  x2="360"
                  y2="40"
                  strokeDasharray="6 6"
                  strokeWidth="2"
                />

                {/* Empirical Calibration Line */}
                <polyline
                  fill="none"
                  stroke="#6366f1"
                  strokeWidth="3.5"
                  points={filledBins
                    .map((bin) => `${calibX(bin.meanPredictedProb)},${calibY(bin.empiricalWinRate)}`)
                    .join(' ')}
                />

                {/* Data Points */}
                {filledBins.map((bin) => {
                  const x = calibX(bin.meanPredictedProb);
                  const y = calibY(bin.empiricalWinRate);
                  return (
                    <g key={bin.bin}>
                      <circle
                        cx={x}
                        cy={y}
                        r="6"
                        fill="#818cf8"
                        stroke="#1e1b4b"
                        strokeWidth="2"
                        className="cursor-pointer hover:r-8 transition-all"
                      />
                    </g>
                  );
                })}

                {/* Axis Labels */}
                <text className="fill-slate-400" x="200" y="397" textAnchor="middle" fontSize="12" fontWeight="600">
                  Predicted Win Probability →
                </text>
                <text className="fill-slate-400"
                  x="-200"
                  y="8"
                  transform="rotate(-90)"
                  textAnchor="middle"
                  fontSize="12"
                  fontWeight="600"
                >
                  Empirical Win Rate →
                </text>
              </svg>
            </div>

            <div className="flex items-center justify-center gap-6 mt-4 text-xs">
              <div className="flex items-center gap-2">
                <div className="w-4 h-0.5 border-t-2 border-dashed border-slate-400" />
                <span className="text-slate-400">Perfect Calibration (y = x)</span>
              </div>
              <div className="flex items-center gap-2">
                <div className="w-3 h-3 rounded-full bg-indigo-500" />
                <span className="text-indigo-300 font-semibold">Empirical Model Bins</span>
              </div>
            </div>
            </div>
          </div>

          {/* Tabular Calibration Bin Breakdown */}
          <div className="bg-surface p-4 rounded-xl border border-slate-800 overflow-x-auto" tabIndex={0} role="region" aria-label="Calibration bins">
            <table className="w-full text-xs text-left">
              <thead>
                <tr className="border-b border-slate-800 text-slate-400 pb-2">
                  <th className="py-2 px-2">Probability Bin</th>
                  <th className="py-2 px-2 text-right">Sample N</th>
                  <th className="py-2 px-2 text-right">Mean Forecast</th>
                  <th className="py-2 px-2 text-right">Empirical Win %</th>
                  <th className="py-2 px-2 text-right">Calibration Error</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-900 font-mono">
                {diagnostics.calibration.map((bin) => {
                  if (!isFilledBin(bin)) {
                    return (
                      <tr key={bin.bin} className="hover:bg-surface-raised/60">
                        <td className="py-2 px-2 font-semibold text-slate-200">{bin.bin}</td>
                        <td className="py-2 px-2 text-right text-slate-400">{bin.count}</td>
                        <td className="py-2 px-2 text-right text-slate-500">not available</td>
                        <td className="py-2 px-2 text-right text-slate-500">not available</td>
                        <td className="py-2 px-2 text-right text-slate-500">not available</td>
                      </tr>
                    );
                  }

                  const error = bin.empiricalWinRate - bin.meanPredictedProb;
                  const isClose = Math.abs(error) < 0.05;

                  return (
                    <tr key={bin.bin} className="hover:bg-surface-raised/60">
                      <td className="py-2 px-2 font-semibold text-slate-200">{bin.bin}</td>
                      <td className="py-2 px-2 text-right text-slate-400">{bin.count}</td>
                      <td className="py-2 px-2 text-right text-indigo-300">
                        {(bin.meanPredictedProb * 100).toFixed(1)}%
                      </td>
                      <td className="py-2 px-2 text-right text-white font-bold">
                        {(bin.empiricalWinRate * 100).toFixed(1)}%
                      </td>
                      <td className="py-2 px-2 text-right">
                        <span
                          className={`px-1.5 py-0.5 rounded ${
                            isClose
                              ? 'bg-emerald-500/10 text-emerald-400'
                              : 'bg-amber-500/10 text-amber-400'
                          }`}
                        >
                          {error >= 0 ? `+${(error * 100).toFixed(1)}%` : `${(error * 100).toFixed(1)}%`}
                        </span>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </div>
      </div>

      {/* Accuracy Drift & Residual Distribution */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        {/* Accuracy Drift Over Seasons */}
        <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-6 space-y-4">
          <div>
            <h3 className="text-lg font-bold text-white flex items-center gap-2">
              <TrendingUp className="w-5 h-5 text-emerald-400" />
              <span>Accuracy Drift Over Time</span>
            </h3>
            <p className="text-xs text-slate-400 mt-1">
              Tracking model stability across consecutive NBA seasons to monitor degradation or drift.
            </p>
          </div>

          <div className="space-y-4">
            {diagnostics.accuracyDrift.map((drift) => (
              <div
                key={drift.season}
                className="bg-surface p-4 rounded-xl border border-slate-800 flex items-center justify-between"
              >
                <div>
                  <div className="text-base font-bold text-white">
                    Season {seasonEndYearLabel(Number(drift.season))}
                  </div>
                  <div className="text-xs text-slate-400">{drift.games} resolved games evaluated</div>
                </div>
                <div className="text-right">
                  <div className="text-xl font-bold text-emerald-400">
                    {(drift.accuracy * 100).toFixed(1)}% Accuracy
                  </div>
                  <div className="text-xs text-slate-400 font-mono">
                    Brier: {drift.brierScore.toFixed(4)}
                  </div>
                </div>
              </div>
            ))}
          </div>
        </div>

        {/* Residual Distribution */}
        <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-6 space-y-4">
          <div>
            <h3 className="text-lg font-bold text-white flex items-center gap-2">
              <BarChart2 className="w-5 h-5 text-amber-400" />
              <span>Forecast Residual Distribution</span>
            </h3>
            <p className="text-xs text-slate-400 mt-1">
              Residual errors (Predicted Win Prob − Actual Outcome) across all resolved games.
              Open a bar for the games behind it; each one opens its replay.
            </p>
          </div>

          <div className="space-y-3">
            {diagnostics.residualDistribution.map((item) => (
              <ResidualBar key={item.bucket} item={item} maxCount={maxResidualCount} />
            ))}
          </div>
        </div>
      </div>

      {/* Classification Matrix, Metrics, and Breakdowns per Population */}
      <ClassificationPanel
        report={diagnostics.genuineForecast?.classification ?? diagnostics.classification}
        title="Genuine pre-game forecasts"
      />
      {backtest && (
        <ClassificationPanel
          report={backtest.classification}
          title="Historical backtest, 2024-2025 and 2025-2026 seasons (hindsight)"
        />
      )}
    </div>
  );
};
