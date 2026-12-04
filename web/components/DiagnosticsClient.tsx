'use client';

import { DiagnosticsDataset } from '@/lib/types';
import CalibrationCurve from './CalibrationCurve';
import { ShieldCheck, Target, Activity, BarChart2, Download } from 'lucide-react';
import { exportToCsv } from '@/lib/exportToCsv';
import { GlossaryTerm } from './Glossary';
import { HowToRead } from './HowToRead';
import { ClassificationPanel } from './ClassificationPanel';

const NOT_AVAILABLE = 'not available';

/** A metric formatted for display, or `not available` (with no unit) when the payload has none. */
const metric = (value: number | null | undefined, digits: number, prefix = '', suffix = '') =>
  typeof value === 'number' ? `${prefix}${value.toFixed(digits)}${suffix}` : NOT_AVAILABLE;

interface DiagnosticsClientProps {
  data: DiagnosticsDataset;
}

export default function DiagnosticsClient({ data }: DiagnosticsClientProps) {
  // Extract latest point from metrics arrays
  const getLatest = <T,>(val: T | T[]): T => {
    if (Array.isArray(val)) {
      return val[val.length - 1];
    }
    return val;
  };

  const latestAccuracy = getLatest(data.overall_accuracy);
  const latestBrier = getLatest(data.overall_brier);
  const latestLogLoss = getLatest(data.overall_logloss);
  const latestGames = getLatest(data.n_games_graded);
  const latestImprovement = getLatest(data.brier_improvement);

  // Trajectory history
  const historyGames = Array.isArray(data.n_games_graded) ? data.n_games_graded : [data.n_games_graded];
  const historyAccuracy = Array.isArray(data.overall_accuracy) ? data.overall_accuracy : [data.overall_accuracy];
  const historyBrier = Array.isArray(data.overall_brier) ? data.overall_brier : [data.overall_brier];
  const historyLogLoss = Array.isArray(data.overall_logloss) ? data.overall_logloss : [data.overall_logloss];

  const handleExportCalibrationCsv = () => {
    exportToCsv(
      data.calibration_curve.filter((b) => b.count > 0) as unknown as Record<string, unknown>[],
      [
        { key: 'bin', label: 'Bin' },
        { key: 'predicted_mid', label: 'Predicted Mid' },
        { key: 'actual_win_rate', label: 'Actual Win Rate' },
        { key: 'count', label: 'Count' },
      ],
      'nfl-calibration-deciles'
    );
  };

  const handleExportTrajectoryCsv = () => {
    const rows = historyGames.map((games, idx) => ({
      checkpoint: idx + 1,
      cumulative_graded: games,
      su_accuracy: historyAccuracy[idx] ?? NOT_AVAILABLE,
      brier_score: historyBrier[idx] ?? NOT_AVAILABLE,
      log_loss: historyLogLoss[idx] ?? NOT_AVAILABLE,
    }));
    exportToCsv(
      rows,
      [
        { key: 'checkpoint', label: 'Evaluation Checkpoint' },
        { key: 'cumulative_graded', label: 'Cumulative Graded' },
        { key: 'su_accuracy', label: 'SU Accuracy' },
        { key: 'brier_score', label: 'Brier Score' },
        { key: 'log_loss', label: 'Log Loss' },
      ],
      'nfl-accuracy-trajectory'
    );
  };

  return (
    <div className="space-y-8">
      {/* Header */}
      <div className="relative pb-6">
        <div>
          <div className="flex items-center gap-2 mb-1">
            <span className="text-xs font-mono font-medium text-emerald-400 bg-emerald-950/60 border border-emerald-800/60 px-2 py-0.5 rounded-full">
              Model Diagnostics & Calibration
            </span>
            <span className="text-xs font-mono text-slate-400">
              {latestGames} Games Graded Out-of-Sample
            </span>
          </div>
          <h1 className="text-2xl sm:text-3xl font-bold tracking-tight text-white">
            <span className="text-emerald-400">NFL</span> Model Calibration, Brier Trajectory & Diagnostics
          </h1>
          <p className="text-slate-400 text-sm mt-1 max-w-3xl">
            Multi-decile probability reliability curves, out-of-sample <GlossaryTerm term="Brier Score" className="text-slate-300" /> trajectories,
            and statistical loss metrics evaluated continuously against a naive coin-flip baseline.
          </p>
        </div>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-emerald-400 via-emerald-500/40 to-transparent" />
      </div>

      <HowToRead pageKey="diagnostics">
        <p>
          The <strong>calibration curve</strong> buckets every graded game by its predicted win probability decile
          (0–10%, 10–20%, etc.) and plots how often the favored side actually won in that bucket &mdash; a
          perfectly calibrated model hugs the diagonal line. <GlossaryTerm term="Brier Score" className="text-slate-300" /> and{' '}
          <GlossaryTerm term="Log Loss" className="text-slate-300" /> both grade predicted probabilities against
          actual outcomes (lower is better for each), but Log Loss punishes a confident, wrong call much harder
          than Brier Score does. Both are compared against an uninformative (always-50%) baseline to show how
          much the model is actually adding.
        </p>
      </HowToRead>

      {/* KPI Stats Grid */}
      <div className="grid grid-cols-2 md:grid-cols-4 gap-4">
        {/* Straight-up Accuracy */}
        <div className="bg-surface-raised/90 border border-slate-800 rounded-xl p-4 shadow-lg">
          <div className="flex items-center justify-between text-slate-400 pb-2">
            <span className="text-xs font-medium">Straight-Up Accuracy</span>
            <Target className="w-4 h-4 text-emerald-400" />
          </div>
          <div className="text-2xl font-bold font-mono text-white">
            {metric(latestAccuracy, 1, '', '%')}
          </div>
          <p className="text-[11px] text-slate-400 mt-1">
            Over {latestGames} graded regular-season games
          </p>
        </div>

        {/* Brier Score */}
        <div className="bg-surface-raised/90 border border-slate-800 rounded-xl p-4 shadow-lg">
          <div className="flex items-center justify-between text-slate-400 pb-2">
            <span className="text-xs font-medium">Ensemble <GlossaryTerm term="Brier Score" className="text-slate-300" /></span>
            <ShieldCheck className="w-4 h-4 text-cyan-400" />
          </div>
          <div className="text-2xl font-bold font-mono text-cyan-400">
            {metric(latestBrier, 4)}
          </div>
          <p className="text-[11px] text-emerald-400 font-mono mt-1">
            {metric(latestImprovement, 2, '+', '%')} vs uninformative ({data.brier_baseline.toFixed(3)})
          </p>
        </div>

        {/* Log Loss */}
        <div className="bg-surface-raised/90 border border-slate-800 rounded-xl p-4 shadow-lg">
          <div className="flex items-center justify-between text-slate-400 pb-2">
            <span className="text-xs font-medium">Cross-Entropy <GlossaryTerm term="Log Loss" className="text-slate-300" /></span>
            <Activity className="w-4 h-4 text-indigo-400" />
          </div>
          <div className="text-2xl font-bold font-mono text-indigo-400">
            {metric(latestLogLoss, 4)}
          </div>
          <p className="text-[11px] text-slate-400 mt-1">
            Penalizes overconfident misclassifications
          </p>
        </div>

        {/* Margin Sigma */}
        <div className="bg-surface-raised/90 border border-slate-800 rounded-xl p-4 shadow-lg">
          <div className="flex items-center justify-between text-slate-400 pb-2">
            <span className="text-xs font-medium">Margin Sigma (σ)</span>
            <BarChart2 className="w-4 h-4 text-amber-400" />
          </div>
          <div className="text-2xl font-bold font-mono text-amber-400">
            {data.margin_sigma.toFixed(1)} pts
          </div>
          <p className="text-[11px] text-slate-400 mt-1">
            HFA parameter: +{data.home_field_adv.toFixed(2)} pts
          </p>
        </div>
      </div>

      {/* Main Calibration Chart & Deciles Breakdown */}
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
        <div className="lg:col-span-2">
          <CalibrationCurve bins={data.calibration_curve} unavailableReason={data.calibration_unavailable_reason} />
        </div>

        {/* Calibration Decile Table */}
        <div className="bg-surface-raised/90 border border-slate-800 rounded-xl p-4 shadow-xl flex flex-col justify-between">
          <div>
            <div className="flex items-center justify-between gap-2">
              <h2 className="text-sm font-semibold text-white mb-2">Decile Probability Breakdown</h2>
              <button
                type="button"
                onClick={handleExportCalibrationCsv}
                title="Export CSV"
                aria-label="Export decile breakdown as CSV"
                data-export-exclude
                className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
              >
                <Download className="w-3.5 h-3.5" />
              </button>
            </div>
            <p className="text-xs text-slate-400 mb-3">
              Sample count and realized win rate per 10% probability bucket.
            </p>

            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs font-mono">
                <thead className="bg-surface/80 text-slate-400 uppercase text-[11px] sm:text-[10px] tracking-wider border-b border-slate-800">
                  <tr>
                    <th className="px-2 py-2">Bin</th>
                    <th className="px-2 py-2 text-right">Pred</th>
                    <th className="px-2 py-2 text-right">Actual</th>
                    <th className="px-2 py-2 text-right">Count</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-800/60">
                  {data.calibration_curve.length === 0 ? (
                    <tr>
                      <td colSpan={4} className="px-2 py-4 text-center text-slate-500">
                        {data.calibration_unavailable_reason || 'not available'}
                      </td>
                    </tr>
                  ) : (
                    data.calibration_curve.map((bin) => {
                      // An empty bin has no realized win rate, whatever the payload carries for it.
                      const actual = bin.count > 0 ? bin.actual_win_rate : null;
                      const diff = actual !== null ? actual - bin.predicted_mid : null;
                      return (
                        <tr key={bin.bin} className="hover:bg-slate-800/40">
                          <td className="px-2 py-1.5 text-slate-300">{bin.bin}</td>
                          <td className="px-2 py-1.5 text-right text-slate-400">
                            {(bin.predicted_mid * 100).toFixed(0)}%
                          </td>
                          <td className="px-2 py-1.5 text-right font-semibold">
                            {actual !== null && diff !== null ? (
                              <span
                                className={
                                  Math.abs(diff) < 0.05
                                    ? 'text-emerald-400'
                                    : Math.abs(diff) < 0.1
                                    ? 'text-amber-400'
                                    : 'text-rose-400'
                                }
                              >
                                {(actual * 100).toFixed(1)}%
                              </span>
                            ) : (
                              <span className="text-slate-500 font-normal">not available</span>
                            )}
                          </td>
                          <td className="px-2 py-1.5 text-right text-slate-400">{bin.count}</td>
                        </tr>
                      );
                    })
                  )}
                </tbody>
              </table>
            </div>
          </div>

          <div className="pt-3 border-t border-slate-800 text-[11px] text-slate-400">
            Total Evaluated Samples: {data.calibration_curve.reduce((s, b) => s + b.count, 0)} predictions
          </div>
        </div>
      </div>

      {/* Accuracy & Loss Trajectory History */}
      <div className="bg-surface-raised/90 border border-slate-800 rounded-xl p-5 shadow-xl">
        <div className="pb-3 border-b border-slate-800 mb-4 flex flex-col sm:flex-row sm:items-center justify-between gap-2">
          <div>
            <h2 className="text-base font-semibold text-white">
              Weekly Accuracy & Loss Trajectory
            </h2>
            <p className="text-xs text-slate-400">
              Progression of model diagnostics across real-time evaluation checkpoints in the 2026 season.
            </p>
          </div>
          <div className="flex items-center gap-2 self-start sm:self-auto">
            <span className="text-xs font-mono text-emerald-400 bg-surface px-2.5 py-1 rounded border border-slate-800">
              {historyGames.length} Evaluation Checkpoints
            </span>
            <button
              type="button"
              onClick={handleExportTrajectoryCsv}
              title="Export CSV"
              aria-label="Export accuracy trajectory as CSV"
              data-export-exclude
              className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
            >
              <Download className="w-3.5 h-3.5" />
            </button>
          </div>
        </div>

        {/* Informative Pipeline Note */}
        <div className="mb-4 p-3 rounded-lg bg-surface/80 border border-slate-800/80 text-xs text-slate-400 flex items-start gap-2.5">
          <Activity className="w-4 h-4 text-emerald-400 flex-shrink-0 mt-0.5" />
          <p className="leading-relaxed">
            <strong className="text-slate-200">Evaluation Cycle Cadence:</strong> Checkpoints trigger sequentially as game slates conclude. Multi-game jumps (+13 to +14 games) capture the bulk Sunday afternoon windows, while single-game increments (+1) record standalone primetime games (Thursday Night Football, Sunday Night Football, and Monday Night Football).
          </p>
        </div>

        <div className="overflow-x-auto">
          <table className="w-full text-left text-xs font-mono">
            <thead className="bg-surface/80 text-slate-400 uppercase text-[11px] sm:text-[10px] tracking-wider border-b border-slate-800">
              <tr>
                <th className="px-3 py-2.5">Evaluation Checkpoint</th>
                <th className="px-3 py-2.5">Slate / Trigger Event</th>
                <th className="px-3 py-2.5 text-right">Cumulative Graded</th>
                <th className="px-3 py-2.5 text-right">SU Accuracy</th>
                <th className="px-3 py-2.5 text-right">Brier Score</th>
                <th className="px-3 py-2.5 text-right">Brier Edge</th>
                <th className="px-3 py-2.5 text-right">Log Loss</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60">
              {historyGames.map((games, idx) => {
                const slateNames = [
                  'Week 3 Final Slate',
                  'Week 4 Sunday Afternoon Block (+14)',
                  'Week 4 Sunday Night Football (+1)',
                  'Week 4 Monday Night Football (+1)',
                  'Week 5 Thursday Night Football (+1)',
                  'Week 5 Sunday Afternoon Block (+13)',
                  'Week 5 Sunday Night Football (+1)',
                  'Week 5 Monday Night Football (+1)',
                ];
                const slateLabel = slateNames[idx] || `Cycle #${idx + 1} Run`;
                const brier = historyBrier[idx];
                const edge =
                  typeof brier === 'number' ? ((data.brier_baseline - brier) / data.brier_baseline) * 100 : null;

                return (
                  <tr key={idx} className="hover:bg-slate-800/40">
                    <td className="px-3 py-2 text-slate-300 font-bold">
                      Checkpoint #{idx + 1}
                    </td>
                    <td className="px-3 py-2 text-slate-400">
                      {slateLabel}
                    </td>
                    <td className="px-3 py-2 text-right text-slate-200 font-semibold">{games}</td>
                    <td className="px-3 py-2 text-right text-emerald-400 font-semibold">
                      {metric(historyAccuracy[idx], 1, '', '%')}
                    </td>
                    <td className="px-3 py-2 text-right text-cyan-400 font-semibold">
                      {metric(brier, 4)}
                    </td>
                    <td className="px-3 py-2 text-right text-emerald-400">
                      {metric(edge, 2, '+', '%')}
                    </td>
                    <td className="px-3 py-2 text-right text-indigo-400">
                      {metric(historyLogLoss[idx], 4)}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </div>

      {/* Classification Matrix, Metrics, and Breakdowns per Population */}
      <ClassificationPanel
        report={data.genuine_pregame?.classification}
        title="Genuine pre-game forecasts"
      />
      <ClassificationPanel
        report={data.historical_backtest?.classification}
        title="Historical backtest"
      />
    </div>
  );
}
