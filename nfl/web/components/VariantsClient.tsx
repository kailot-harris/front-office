'use client';

import { DiagnosticsDataset, VariantComparison } from '@/lib/types';
import { Layers, Sliders, Cpu, Shuffle, HelpCircle, Download } from 'lucide-react';
import { exportToCsv } from '@/lib/exportToCsv';
import { MethodologyLink } from './MethodologyNotes';
import { HowToRead } from './HowToRead';
import { VariantComparisonPanel } from './VariantComparisonPanel';
import { DataStamp } from '@/components/DataStamp';
import { DATA_SOURCES, generatedAtOf } from '@/lib/dataStamp';

interface VariantsClientProps {
  data: DiagnosticsDataset;
  variantComparison?: VariantComparison | null;
}

const NOT_AVAILABLE = 'not available';

const fixed4 = (value: number | null | undefined) =>
  typeof value === 'number' ? value.toFixed(4) : NOT_AVAILABLE;

const percent = (value: number | undefined) =>
  typeof value === 'number' ? `${(value * 100).toFixed(0)}%` : NOT_AVAILABLE;

export default function VariantsClient({ data, variantComparison = null }: VariantsClientProps) {
  const weights = data.ensemble_weights as DiagnosticsDataset['ensemble_weights'] | undefined;
  const ridge = weights?.ridge_massey;
  const elo = weights?.elo_dynamic;
  const mix = typeof ridge === 'number' && typeof elo === 'number' ? { ridge, elo } : null;

  const variants = [
    {
      id: 'ridge_massey',
      name: 'Ridge Massey Ratings',
      weight: ridge,
      color: 'emerald',
      description:
        'L2-regularized point differential regression with opponent strength adjustments, home field advantage isolation, and rolling exponential time-decay weighting.',
      features: [
        'L2 regularization (λ tuned via 5-fold CV)',
        'Opponent-adjusted margin of victory',
        'Garbage time margin decay clamping',
        'Direct offensive/defensive rating decomposition',
      ],
      pros: 'Stable across large sample sizes, resists recency bias, highly predictive on neutral fields.',
      cons: 'Slower to adjust to sudden roster shocks or key injuries within short weeks.',
    },
    {
      id: 'elo_dynamic',
      name: 'Dynamic K-Factor Elo',
      weight: elo,
      color: 'cyan',
      description:
        'Sequential match-by-match rating engine scaling updates by margin of victory and Elo difference. Anchored to a 1500 mean.',
      features: [
        'MOV multiplier: ln(max(MOV, 1) + 1) * (2.2 / (0.001 * ΔElo_winner + 2.2))',
        'Mean reversion to 1500 between seasons (1/3 regression)',
        '48-Elo-point home-field advantage',
        'Weekly rapid convergence',
      ],
      pros: 'Rapidly catches momentum shifts, coaching upgrades, and breakout team streaks.',
      cons: 'Can overreact to blowout games against heavily compromised backup quarterbacks.',
    },
  ];

  const candidateModels = [
    {
      id: 'epa_differential',
      number: 'Candidate Model #4',
      name: 'Net EPA / Early-Down Success Rate Regression',
      evaluatedWeight: NOT_AVAILABLE,
      liftStatus: NOT_AVAILABLE,
      finding:
        'Would add net EPA and early-down success rate as a separate estimator alongside Ridge-Massey and Elo. Not yet evaluated.',
      recommendation: 'Not part of the production ensemble.',
    },
    {
      id: 'situational_fatigue',
      number: 'Candidate Model #5',
      name: 'Standalone Rest & Travel Circadian Model',
      evaluatedWeight: NOT_AVAILABLE,
      liftStatus: NOT_AVAILABLE,
      finding:
        'Would model rest, travel and circadian effects as a standalone win-probability estimator. Not yet evaluated.',
      recommendation: 'Not part of the production ensemble.',
    },
  ];

  // Production figures come from the backtest harness row in the payload; the
  // candidate architectures have no harness row, so they carry none.
  const backtest = data.production_backtest;
  const backtestBrier = fixed4(backtest?.brier);
  const backtestLogLoss = fixed4(backtest?.logloss);
  const backtestGames =
    typeof backtest?.n_games === 'number' ? backtest.n_games.toLocaleString('en-US') : NOT_AVAILABLE;
  const backtestRunDate = backtest?.run_at ? backtest.run_at.slice(0, 10) : NOT_AVAILABLE;

  const unavailableFigures = {
    brier_score: NOT_AVAILABLE,
    log_loss: NOT_AVAILABLE,
    n_games: NOT_AVAILABLE,
    run_date: NOT_AVAILABLE,
  };

  const ablationBenchmarks = [
    {
      architecture: '2-Model Baseline (Production)',
      weight_distribution: mix ? `Ridge (${percent(mix.ridge)}) + Elo (${percent(mix.elo)})` : NOT_AVAILABLE,
      brier_score: backtestBrier,
      log_loss: backtestLogLoss,
      n_games: typeof backtest?.n_games === 'number' ? String(backtest.n_games) : NOT_AVAILABLE,
      run_date: backtestRunDate,
      status: 'Active Production',
      isProduction: true,
    },
    {
      architecture: '3-Model Variant (+ Net EPA)',
      weight_distribution: 'Ridge (45%) + Elo (45%) + EPA (10%)',
      ...unavailableFigures,
      status: NOT_AVAILABLE,
      isProduction: false,
    },
    {
      architecture: '3-Model Variant (+ Rest / Fatigue)',
      weight_distribution: 'Ridge (45%) + Elo (45%) + Rest (10%)',
      ...unavailableFigures,
      status: NOT_AVAILABLE,
      isProduction: false,
    },
  ];

  const handleExportAblationCsv = () => {
    exportToCsv(
      ablationBenchmarks as unknown as Record<string, unknown>[],
      [
        { key: 'architecture', label: 'Ensemble Architecture' },
        { key: 'weight_distribution', label: 'Weight Distribution' },
        { key: 'brier_score', label: 'Brier Score' },
        { key: 'log_loss', label: 'Log Loss' },
        { key: 'n_games', label: 'Backtest Games' },
        { key: 'run_date', label: 'Backtest Run Date' },
        { key: 'status', label: 'Ensemble Status' },
      ],
      'nfl-ablation-benchmarks'
    );
  };

  return (
    <div className="space-y-8">
      {/* Header */}
      <div className="relative pb-6">
        <div>
          <div className="flex items-center gap-2 mb-1">
            <span className="text-xs font-mono font-medium text-emerald-400 bg-emerald-950/60 border border-emerald-800/60 px-2 py-0.5 rounded-full">
              Model Architecture & Variants
            </span>
            <span className="text-xs font-mono text-slate-400">
              2-Model Production Ensemble
            </span>
          </div>
          <h1 className="text-2xl sm:text-3xl font-bold tracking-tight text-white">
            <span className="text-emerald-400">NFL</span> Multi-Model Architecture & Ensemble Weights
          </h1>
          <DataStamp generatedAt={generatedAtOf(data, variantComparison)} source={DATA_SOURCES.nflverse} />
          <p className="text-slate-400 text-sm mt-1 max-w-3xl">
            The forecast combines two models built only from game results: a margin-based team rating
            (Ridge-Massey) and Elo. Combining them is steadier than either alone.{' '}
            <MethodologyLink href="/variants/methodology/" />
          </p>
        </div>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-emerald-400 via-emerald-500/40 to-transparent" />
      </div>

      <HowToRead pageKey="variants">
        <p>
          The published model is an <strong>ensemble</strong> &mdash; a weighted blend of two independently-built
          rating systems, not a single algorithm. Each component&apos;s weight is fixed in the model
          configuration and shown below.
        </p>
      </HowToRead>

      <VariantComparisonPanel comparison={variantComparison} />

      {/* Ensemble Weight Visualization Bar */}
      <div className="bg-surface-raised/90 border border-slate-800 rounded-xl p-5 shadow-xl">
        <div className="flex items-center justify-between pb-3 border-b border-slate-800 mb-4">
          <div className="flex items-center gap-2">
            <Sliders className="w-4 h-4 text-emerald-400" />
            <h2 className="text-sm font-semibold text-white">Production Ensemble Weight Allocation</h2>
          </div>
          <span className="text-xs font-mono text-slate-400">Normalized ∑ = 100%</span>
        </div>

        {/* Visual Bar */}
        {mix && (
          <div className="h-6 w-full rounded-lg overflow-hidden flex shadow-inner bg-surface p-0.5 border border-slate-800">
            <div
              style={{ width: `${mix.ridge * 100}%` }}
              className="h-full bg-gradient-to-r from-emerald-600 to-emerald-500 flex items-center justify-center text-[11px] font-mono font-bold text-white shadow-sm"
            >
              Ridge {percent(mix.ridge)}
            </div>
            <div
              style={{ width: `${mix.elo * 100}%` }}
              className="h-full bg-gradient-to-r from-cyan-600 to-cyan-500 flex items-center justify-center text-[11px] font-mono font-bold text-white shadow-sm"
            >
              Elo {percent(mix.elo)}
            </div>
          </div>
        )}

        <div className="flex justify-between items-center text-xs font-mono text-slate-400 mt-3 pt-2 border-t border-slate-800/60">
          <span>
            {mix
              ? `Formula: P(final) = ${mix.ridge.toFixed(2)} · P(Ridge) + ${mix.elo.toFixed(2)} · P(Elo)`
              : `Ensemble weights: ${NOT_AVAILABLE}`}{' '}
            (100% Ridge when live Elo is unavailable)
          </span>
        </div>
      </div>

      {/* Model Cards Grid */}
      <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
        {variants.map((v) => (
          <div
            key={v.id}
            className="bg-surface-raised/90 border border-slate-800 rounded-xl p-5 shadow-lg flex flex-col justify-between"
          >
            <div>
              <div className="flex items-center justify-between pb-3 border-b border-slate-800 mb-3">
                <div className="flex items-center gap-2">
                  {v.id === 'ridge_massey' ? (
                    <Cpu className="w-5 h-5 text-emerald-400" />
                  ) : (
                    <Shuffle className="w-5 h-5 text-cyan-400" />
                  )}
                  <h2 className="text-base font-bold text-white">{v.name}</h2>
                </div>
                <span className="text-xs font-mono font-bold px-2 py-0.5 rounded bg-surface border border-slate-800 text-white">
                  {typeof v.weight === 'number' ? `${percent(v.weight)} Weight` : `Weight: ${NOT_AVAILABLE}`}
                </span>
              </div>

              <p className="text-xs text-slate-300 leading-relaxed mb-4">
                {v.description}
              </p>

              {/* Core Features */}
              <div className="mb-4">
                <span className="text-[11px] sm:text-[10px] font-mono uppercase text-slate-500 block mb-1.5 font-bold">
                  Core Mathematical Properties
                </span>
                <ul className="space-y-1.5">
                  {v.features.map((feat, i) => (
                    <li key={i} className="text-xs text-slate-400 flex items-start gap-1.5">
                      <span className="text-emerald-400 mt-0.5">•</span>
                      <span>{feat}</span>
                    </li>
                  ))}
                </ul>
              </div>
            </div>

            {/* Strengths & Weaknesses */}
            <div className="pt-3 border-t border-slate-800/80 space-y-2 text-xs">
              <div>
                <span className="text-emerald-400 font-semibold font-mono text-[11px]">Advantage: </span>
                <span className="text-slate-300">{v.pros}</span>
              </div>
              <div>
                <span className="text-amber-400 font-semibold font-mono text-[11px]">Mitigation: </span>
                <span className="text-slate-400">{v.cons}</span>
              </div>
            </div>
          </div>
        ))}
      </div>

      {/* Candidate Models #4 & #5 Section */}
      <div className="bg-surface-raised/90 border border-slate-800 rounded-xl p-5 shadow-xl space-y-4">
        <div className="flex items-center justify-between pb-3 border-b border-slate-800">
          <div className="flex items-center gap-2">
            <Layers className="w-5 h-5 text-amber-400" />
            <div>
              <h2 className="text-base font-bold text-white">
                Candidate Models (Models #4 & #5)
              </h2>
              <p className="text-xs text-slate-400">
                Possible 4th and 5th ensemble components. This section is not yet evaluated.
              </p>
            </div>
          </div>
          <span className="text-xs font-mono px-2.5 py-1 rounded bg-surface border border-slate-800 text-amber-400 font-semibold">
            Not yet evaluated
          </span>
        </div>

        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
          {candidateModels.map((cand) => (
            <div
              key={cand.id}
              className="p-4 rounded-lg bg-surface/70 border border-slate-800/80 space-y-3"
            >
              <div className="flex items-center justify-between">
                <div>
                  <span className="text-[11px] sm:text-[10px] font-mono text-amber-400 block uppercase font-bold">
                    {cand.number}
                  </span>
                  <h3 className="text-sm font-bold text-white">{cand.name}</h3>
                </div>
                <span className="text-[11px] font-mono font-bold px-2 py-0.5 rounded bg-surface-raised border border-slate-700 text-slate-400">
                  Weight: {cand.evaluatedWeight}
                </span>
              </div>

              <div className="text-xs space-y-2">
                <div className="flex items-center justify-between text-[11px] font-mono bg-surface-raised/60 p-2 rounded border border-slate-800">
                  <span className="text-slate-400">Out-of-Sample Lift:</span>
                  <span className="text-rose-400 font-bold">{cand.liftStatus}</span>
                </div>
                <p className="text-slate-300 leading-relaxed text-xs">
                  {cand.finding}
                </p>
                <div className="pt-2 border-t border-slate-800/80 text-[11px] text-slate-400">
                  <strong className="text-slate-300">Decision: </strong>
                  {cand.recommendation}
                </div>
              </div>
            </div>
          ))}
        </div>

        {/* Ablation Benchmark Table */}
        <div className="flex items-center justify-end pt-2">
          <button
            type="button"
            onClick={handleExportAblationCsv}
            title="Export CSV"
            aria-label="Export ablation benchmark table as CSV"
            data-export-exclude
            className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
          >
            <Download className="w-3.5 h-3.5" />
          </button>
        </div>
        <div className="overflow-x-auto">
          <table className="w-full text-left text-xs font-mono">
            <thead className="bg-surface/90 text-slate-400 uppercase text-[11px] sm:text-[10px] tracking-wider border-b border-slate-800">
              <tr>
                <th className="px-3 py-2">Ensemble Architecture</th>
                <th className="px-3 py-2">Weight Distribution</th>
                <th className="px-3 py-2 text-right">Brier Score</th>
                <th className="px-3 py-2 text-right">Log Loss</th>
                <th className="px-3 py-2 text-center">Ensemble Status</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60">
              {ablationBenchmarks.map((row) => {
                const muted = 'text-slate-500 font-semibold';
                const figure = (value: string) =>
                  row.isProduction && value !== NOT_AVAILABLE ? 'text-emerald-400 font-bold' : muted;
                return (
                  <tr
                    key={row.architecture}
                    className={row.isProduction ? 'bg-accent-950/20 hover:bg-accent-950/30' : 'hover:bg-slate-800/40'}
                  >
                    <td className={`px-3 py-2 ${row.isProduction ? 'text-white font-bold' : 'text-slate-400'}`}>
                      {row.architecture}
                    </td>
                    <td className={`px-3 py-2 ${row.isProduction ? 'text-slate-300' : 'text-slate-400'}`}>
                      {row.weight_distribution}
                    </td>
                    <td className={`px-3 py-2 text-right ${figure(row.brier_score)}`}>{row.brier_score}</td>
                    <td className={`px-3 py-2 text-right ${figure(row.log_loss)}`}>{row.log_loss}</td>
                    <td className={`px-3 py-2 text-center ${row.isProduction ? 'text-accent-400 font-bold' : muted}`}>
                      {row.status}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </div>

      {/* Mathematical Ensembling Notes */}
      <div className="bg-surface-raised/90 border border-slate-800 rounded-xl p-5 shadow-lg">
        <div className="flex items-center gap-2 pb-3 border-b border-slate-800 mb-3 text-white font-semibold">
          <HelpCircle className="w-4 h-4 text-emerald-400" />
          <span>Why Ensemble Independent Estimators?</span>
        </div>
        <p className="text-xs text-slate-300 leading-relaxed max-w-4xl">
          By ensembling an econometric regularized matrix regression (Ridge Massey) with a time-series Markovian
          rating updater (Elo), the meta-predictor suppresses individual model variance without inflating
          prediction bias. When live Elo is unavailable for a matchup, the ensemble falls back to 100%
          Ridge-Massey.
        </p>
        <p className="text-xs text-slate-300 leading-relaxed max-w-4xl mt-2">
          Production walk-forward backtest: Brier score {backtestBrier}, log loss {backtestLogLoss}, games
          evaluated {backtestGames}, harness run date {backtestRunDate}.
        </p>
      </div>
    </div>
  );
}
