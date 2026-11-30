'use client';

import React, { useState, useMemo } from 'react';
import { TeamProjection, ModelMetadata } from '@/lib/types';
import { GitCompare, Download } from 'lucide-react';
import { TeamLogo } from '@/components/TeamLogo';
import { BrierScoreComparison } from '@/components/BrierScoreComparison';
import { AnimatedMediaCard } from '@/components/AnimatedMediaCard';
import { SeasonSourceBadge } from '@/components/SeasonSourceBadge';
import { exportToCsv } from '@/lib/exportToCsv';
import { formatSeasonLabel } from '@/lib/season';

interface VariantsClientProps {
  teams: TeamProjection[];
  metadata?: ModelMetadata;
}

type VariantKey =
  | 'ensemble'
  | 'variant_bottom_up'
  | 'variant_rapm'
  | 'variant_shot_fatigue'
  | 'variant_embeddings';

type ModelVariantKey = Exclude<VariantKey, 'ensemble'>;

/**
 * One variant's projected wins for a team. A variant whose input was missing for
 * the team publishes null with a reason (#283); show that instead of a number.
 */
export const VariantWinsCell: React.FC<{ value: number | null; ens: number; reason: string | null }> = ({
  value,
  ens,
  reason,
}) => {
  if (value === null) {
    return (
      <span className="text-slate-500 italic" title={reason ?? undefined}>
        not available
        {reason && <span className="block not-italic text-[10px] text-slate-500 max-w-[12rem] mx-auto">{reason}</span>}
      </span>
    );
  }
  return (
    <span className={value > ens ? 'text-emerald-400 font-semibold' : value < ens ? 'text-rose-400' : ''}>
      {value.toFixed(1)}
    </span>
  );
};

export const VariantsClient: React.FC<VariantsClientProps> = ({ teams, metadata }) => {
  const [activeVariant, setActiveVariant] = useState<VariantKey>('ensemble');
  const [divergenceSort, setDivergenceSort] = useState<'divergence' | 'alpha' | 'wins'>('divergence');

  // The season each variant's inputs were observed in, read off the pipeline's own
  // metadata rather than hardcoded here — an engine that starts pooling a different
  // span should change this label without a code edit. The ensemble spans whatever
  // its components span, so it lists the distinct set.
  const sourceSeasons = useMemo(() => {
    const m = metadata?.models;
    const per: Partial<Record<VariantKey, string | null | undefined>> = {
      variant_bottom_up: m?.variant_bottom_up?.source_season_label,
      variant_rapm: m?.variant_rapm?.source_season_label,
      variant_shot_fatigue: m?.variant_shot_fatigue?.source_season_label,
      variant_embeddings: m?.variant_embeddings?.source_season_label,
    };
    const spans = Array.from(
      new Set(
        Object.values(per)
          .filter((s): s is string => typeof s === 'string' && s.length > 0)
          .flatMap((s) => s.split('+').map((p) => p.trim()))
      )
    ).sort();
    return { ...per, ensemble: spans.length > 0 ? spans.join(' + ') : null };
  }, [metadata]);

  const variantDetails: Record<
    VariantKey,
    {
      id: VariantKey;
      name: string;
      weightBadge: string;
      description: string;
      strengths: string[];
      methodology: string;
    }
  > = {
    ensemble: {
      id: 'ensemble',
      name: 'Multi-Model Ensemble Blend',
      weightBadge: 'Combined 100%',
      description:
        'Optimal weighted blend aggregating Production Bottom-Up (35%), Possession-Level RAPM (25%), Shot-Quality Fatigue (20%), and Latent Style Embeddings (20%).',
      strengths: [
        'Minimizes overall predictive variance and overfitting to single stat engines',
        'Balanced shrinkage against noise in early-season rotation adjustments',
        'Consistently lowest Brier score in historical cross-validation (0.2284 vs 0.237-0.244 for single variants)',
      ],
      methodology:
        'Game-by-game Pythagorean margin expectation computed from linear blend of variant offensive and defensive ratings, simulated over 1,000 independent seasons.',
    },
    variant_bottom_up: {
      id: 'variant_bottom_up',
      name: 'Production Bottom-Up Rotation BPM',
      weightBadge: 'Weight 35%',
      description:
        'Minute-weighted player Box Plus-Minus ratings aggregated over 240-minute active roster rotations.',
      strengths: [
        'Directly reflects depth chart minutes and individual player scoring/rebound efficiency',
        'Highly responsive to player transactions and depth changes',
        'Captures stars minute load impact directly',
      ],
      methodology:
        'Transforms 330 rotation players projected BPM and minutes into team net rating per 100 possessions.',
    },
    variant_rapm: {
      id: 'variant_rapm',
      name: 'Possession-Level RAPM (ORAPM / DRAPM)',
      weightBadge: 'Weight 25%',
      description:
        'Ridge-regularized adjusted plus-minus fit one row per possession, separating offensive from defensive impact and centered across league possessions.',
      strengths: [
        'Free from box-score bias (screen assists, box-outs, rim deterrence)',
        'Offence and defence estimated as separate coefficient blocks, not inferred from one combined number',
        'Ridge prior mitigates collinearity among frequent lineup pairings',
      ],
      methodology:
        'Every possession enters as one row — offensive five in one block, defensive five in another, against points scored — solved by L2 ridge with the penalty chosen by 5-fold cross-validation on held-out possessions.',
    },
    variant_shot_fatigue: {
      id: 'variant_shot_fatigue',
      name: 'Shot Quality & Circadian Travel Fatigue',
      weightBadge: 'Weight 20%',
      description:
        'Bottom-up ratings adjusted for spatial shot-quality regression and travel/circadian rest fatigue.',
      strengths: [
        'Penalizes teams on 3-in-4 nights and back-to-backs crossing multiple time zones',
        'Accounts for expected eFG% based on shot location and defender proximity',
        'Superior accuracy in second halves of road back-to-backs',
      ],
      methodology:
        'Applies fatigue discount factor and expected shot quality differential to adjust baseline team projected margins.',
    },
    variant_embeddings: {
      id: 'variant_embeddings',
      name: '16-D Style Latent Embeddings',
      weightBadge: 'Weight 20%',
      description:
        'Pythagorean expected win probability modulated by 16-dimensional team stylistic similarity matrix.',
      strengths: [
        'Captures stylistic matchup friction (pace clashing, offensive rebounding vs transition defense)',
        'Non-linear team interaction modeling via latent neural embeddings',
        'Identifies stylistic kryptonite matchups between top tier contenders',
      ],
      methodology:
        'Neural graph representations projected to 16 dimensions; cosine similarity modulates expected win margin.',
    },
  };

  // Compute divergence/disagreement metrics for each team across the 4 variants
  const teamsWithDivergence = useMemo(() => {
    return teams.map((t) => {
      const bu = t.variant_bottom_up_mean_wins;
      const rapm = t.variant_rapm_mean_wins;
      const sf = t.variant_shot_fatigue_mean_wins;
      const emb = t.variant_embeddings_mean_wins;
      // Only the variants this team has: a null one (missing input, #283) is
      // left out rather than read as zero wins.
      const values = [bu, rapm, sf, emb].filter((v): v is number => v !== null);
      const minVal = values.length > 1 ? Math.min(...values) : 0;
      const maxVal = values.length > 1 ? Math.max(...values) : 0;
      const spread = maxVal - minVal;
      const variance = values.length
        ? values.reduce((acc, v) => acc + Math.pow(v - t.ensemble_mean_wins, 2), 0) / values.length
        : 0;
      const divergenceStd = Math.sqrt(variance);

      // Which model likes them most/least?
      const modelScores = [
        { model: 'Bottom-Up BPM', wins: bu },
        { model: 'Possession-Level RAPM', wins: rapm },
        { model: 'Shot & Fatigue', wins: sf },
        { model: '16-D Embeddings', wins: emb },
      ].filter((m): m is { model: string; wins: number } => m.wins !== null);
      modelScores.sort((a, b) => b.wins - a.wins);

      return {
        ...t,
        spread,
        divergenceStd,
        highestModel: modelScores[0] ?? null,
        lowestModel: modelScores.length > 1 ? modelScores[modelScores.length - 1] : null,
        variantReasons: {
          variant_bottom_up: t.variant_bottom_up_unavailable_reason ?? null,
          variant_rapm: t.variant_rapm_unavailable_reason ?? null,
          variant_shot_fatigue: t.variant_shot_fatigue_unavailable_reason ?? null,
          variant_embeddings: t.variant_embeddings_unavailable_reason ?? null,
        } as Record<ModelVariantKey, string | null>,
        variantWins: {
          ensemble: t.ensemble_mean_wins,
          variant_bottom_up: bu,
          variant_rapm: rapm,
          variant_shot_fatigue: sf,
          variant_embeddings: emb,
        },
        variantPlayoffs: {
          ensemble: t.ensemble_playoff_prob,
          variant_bottom_up: t.variant_bottom_up_playoff_prob,
          variant_rapm: t.variant_rapm_playoff_prob,
          variant_shot_fatigue: t.variant_shot_fatigue_playoff_prob,
          variant_embeddings: t.variant_embeddings_playoff_prob,
        },
        variantTitle: {
          ensemble: t.ensemble_title_prob,
          variant_bottom_up: t.variant_bottom_up_title_prob,
          variant_rapm: t.variant_rapm_title_prob,
          variant_shot_fatigue: t.variant_shot_fatigue_title_prob,
          variant_embeddings: t.variant_embeddings_title_prob,
        },
      };
    });
  }, [teams]);

  const sortedDivergenceTeams = useMemo(() => {
    return [...teamsWithDivergence].sort((a, b) => {
      if (divergenceSort === 'divergence') return b.spread - a.spread;
      if (divergenceSort === 'alpha') return a.team.localeCompare(b.team);
      return b.ensemble_mean_wins - a.ensemble_mean_wins;
    });
  }, [teamsWithDivergence, divergenceSort]);

  const currentVariantInfo = variantDetails[activeVariant];

  const handleExportCsv = () => {
    const rows = sortedDivergenceTeams.map((team) => ({
      team: team.team,
      team_name: team.team_name,
      ensemble_mean_wins: team.ensemble_mean_wins,
      variant_bottom_up: team.variantWins.variant_bottom_up,
      variant_rapm: team.variantWins.variant_rapm,
      variant_shot_fatigue: team.variantWins.variant_shot_fatigue,
      variant_embeddings: team.variantWins.variant_embeddings,
      spread: team.spread,
    }));
    exportToCsv(
      rows,
      [
        { key: 'team_name', label: 'Team' },
        { key: 'ensemble_mean_wins', label: 'Ensemble' },
        { key: 'variant_bottom_up', label: 'Bottom-Up BPM' },
        { key: 'variant_rapm', label: 'Possession-Level RAPM' },
        { key: 'variant_shot_fatigue', label: 'Shot & Fatigue' },
        { key: 'variant_embeddings', label: '16-D Embeddings' },
        { key: 'spread', label: 'Variant Spread' },
      ],
      'model-variants-matrix'
    );
  };

  return (
    <div className="space-y-6">
      {/* Variant Selector Tabs */}
      <div className="flex flex-wrap items-center gap-2 border-b border-slate-800 pb-3">
        {(Object.keys(variantDetails) as VariantKey[]).map((key) => {
          const detail = variantDetails[key];
          const isActive = activeVariant === key;
          return (
            <button
              key={key}
              onClick={() => setActiveVariant(key)}
              className={`flex items-center gap-2 px-4 py-2.5 rounded-lg text-sm font-semibold transition-all ${
                isActive
                  ? 'bg-accent-600 text-white shadow-lg shadow-accent-600/30'
                  : 'bg-surface-raised text-slate-300 hover:text-white hover:bg-slate-800 border border-slate-800'
              }`}
            >
              <span>{detail.name}</span>
              <span
                className={`text-[11px] px-2 py-0.5 rounded-full ${
                  isActive ? 'bg-black/25 text-white' : 'bg-slate-800 text-slate-400'
                }`}
              >
                {detail.weightBadge}
              </span>
              {sourceSeasons[key] && (
                <span
                  className={`text-[11px] sm:text-[10px] font-mono ${
                    isActive ? 'text-white/90' : 'text-slate-500'
                  }`}
                  title={`Inputs observed in ${sourceSeasons[key]}, projected onto the current season`}
                >
                  {formatSeasonLabel(sourceSeasons[key])}
                </span>
              )}
            </button>
          );
        })}
      </div>

      {/* Active Variant Architecture Card */}
      <div className="bg-surface-raised/80 border border-slate-800 rounded-xl p-6 space-y-4">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <div className="flex flex-wrap items-center gap-3">
              <h2 className="text-xl font-bold text-white">{currentVariantInfo.name}</h2>
              <span className="px-2.5 py-0.5 rounded-full text-xs font-semibold bg-indigo-500/20 text-indigo-300 border border-indigo-500/30">
                {currentVariantInfo.weightBadge}
              </span>
              <SeasonSourceBadge
                season={sourceSeasons[activeVariant]}
                label="Fit on"
                title={`This variant's inputs are observed ${sourceSeasons[activeVariant]} data, projected forward onto the current season.`}
              />
            </div>
            <p className="text-slate-300 text-sm mt-1">{currentVariantInfo.description}</p>
            {activeVariant !== 'ensemble' && metadata?.models[activeVariant]?.unavailable_reason && (
              <p className="text-amber-300 text-xs mt-2" role="note">
                {metadata.models[activeVariant].available === false
                  ? 'Not available this run'
                  : `Not available for ${metadata.models[activeVariant].teams_unavailable?.join(', ') ?? 'some teams'}`}
                : {metadata.models[activeVariant].unavailable_reason}
              </p>
            )}
          </div>
          <div className="text-xs text-slate-400 bg-surface p-3 rounded-lg border border-slate-800 max-w-sm">
            <span className="text-amber-400 font-semibold block mb-0.5">Methodology:</span>
            {currentVariantInfo.methodology}
          </div>
        </div>

        <div>
          <h4 className="text-xs font-bold uppercase tracking-wider text-slate-400 mb-2">
            Key Architectural Advantages
          </h4>
          <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
            {currentVariantInfo.strengths.map((s, idx) => (
              <div
                key={idx}
                className="bg-surface/60 border border-slate-800/80 rounded-lg p-3 text-xs text-slate-300 flex items-start gap-2"
              >
                <div className="w-1.5 h-1.5 rounded-full bg-emerald-400 mt-1 flex-shrink-0" />
                <span>{s}</span>
              </div>
            ))}
          </div>
        </div>
      </div>

      {/* Historical Cross-Validation: Brier Score Calibration Visualization */}
      <BrierScoreComparison />

      {/* Offensive vs Defensive Efficiency Net Rating Quadrant Scatter Animation */}
      <div className="pt-2">
        <AnimatedMediaCard
          name="gif_net_rating_quadrant"
          title="Offensive vs Defensive Efficiency Dynamics (Net Rating Quadrant)"
          alt="Animated scatter plot showing team positions on offensive and defensive efficiency axes with league-average quadrant dividers"
          caption="Evolution of offensive rating (x-axis) vs defensive rating (y-axis, inverted) throughout the season. Upper-right quadrant represents two-way championship-caliber efficiency."
        />
      </div>

      {/* Model Divergence & Disagreement Matrix */}
      <div className="space-y-4">
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
          <div>
            <h3 className="text-lg font-bold text-white flex items-center gap-2">
              <GitCompare className="w-5 h-5 text-indigo-400" />
              <span>Model Divergence & Disagreement Matrix</span>
            </h3>
            <p className="text-xs text-slate-400">
              Comparing win totals projected across all 4 modeling variants to identify where systems diverge most.
            </p>
          </div>
          <div className="flex items-center gap-2 text-xs">
            <span className="text-slate-400">Sort by:</span>
            <div role="tablist" aria-label="Divergence sort" className="inline-flex rounded-lg bg-surface p-1 border border-slate-800">
              <button role="tab" aria-selected={divergenceSort === 'divergence'}
                onClick={() => setDivergenceSort('divergence')}
                className={`px-2.5 py-1 rounded text-xs font-semibold ${
                  divergenceSort === 'divergence'
                    ? 'bg-accent-600 text-white'
                    : 'text-slate-400 hover:text-white'
                }`}
              >
                Max Spread
              </button>
              <button role="tab" aria-selected={divergenceSort === 'wins'}
                onClick={() => setDivergenceSort('wins')}
                className={`px-2.5 py-1 rounded text-xs font-semibold ${
                  divergenceSort === 'wins' ? 'bg-accent-600 text-white' : 'text-slate-400 hover:text-white'
                }`}
              >
                Ensemble Wins
              </button>
              <button role="tab" aria-selected={divergenceSort === 'alpha'}
                onClick={() => setDivergenceSort('alpha')}
                className={`px-2.5 py-1 rounded text-xs font-semibold ${
                  divergenceSort === 'alpha' ? 'bg-accent-600 text-white' : 'text-slate-400 hover:text-white'
                }`}
              >
                Team A-Z
              </button>
            </div>
            <button
              type="button"
              onClick={handleExportCsv}
              title="Export CSV"
              aria-label="Export model variants table as CSV"
              className="p-1.5 rounded-lg border border-slate-800 text-slate-400 hover:text-white hover:border-slate-600 transition-colors"
            >
              <Download className="w-3.5 h-3.5" />
            </button>
          </div>
        </div>

        {/* Matrix Table */}
        <div className="bg-surface-raised/70 border border-slate-800 rounded-xl overflow-hidden shadow-xl">
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm border-collapse">
              <thead>
                <tr className="bg-surface/80 border-b border-slate-800 text-slate-400 text-xs">
                  <th className="py-3 px-4">Team</th>
                  <th className="py-3 px-3 text-center bg-indigo-950/30 text-indigo-300 font-bold">
                    Ensemble
                  </th>
                  <th className="py-3 px-3 text-center">
                    <div>Bottom-Up BPM</div>
                    <div className="text-[11px] sm:text-[10px] text-slate-500 font-normal">35% Weight</div>
                  </th>
                  <th className="py-3 px-3 text-center">
                    <div>Possession-Level RAPM</div>
                    <div className="text-[11px] sm:text-[10px] text-slate-500 font-normal">25% Weight</div>
                  </th>
                  <th className="py-3 px-3 text-center">
                    <div>Shot & Fatigue</div>
                    <div className="text-[11px] sm:text-[10px] text-slate-500 font-normal">20% Weight</div>
                  </th>
                  <th className="py-3 px-3 text-center">
                    <div>16-D Embeddings</div>
                    <div className="text-[11px] sm:text-[10px] text-slate-500 font-normal">20% Weight</div>
                  </th>
                  <th className="py-3 px-4 text-center">
                    <div>Variant Spread</div>
                    <div className="text-[11px] sm:text-[10px] text-slate-500 font-normal">Max - Min Δ</div>
                  </th>
                  <th className="py-3 px-4">Model Consensus & Disagreement</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/60 font-sans">
                {sortedDivergenceTeams.map((team) => {
                  const bu = team.variantWins.variant_bottom_up;
                  const rapm = team.variantWins.variant_rapm;
                  const sf = team.variantWins.variant_shot_fatigue;
                  const emb = team.variantWins.variant_embeddings;
                  const ens = team.ensemble_mean_wins;

                  const isHighDivergence = team.spread >= 9.0;
                  const isModerateDivergence = team.spread >= 6.0 && team.spread < 9.0;

                  return (
                    <tr
                      key={team.team}
                      className="hover:bg-slate-800/40 transition-colors text-slate-200"
                    >
                      <td className="py-3 px-4">
                        <div className="flex items-center gap-2.5">
                          <div className="w-8 h-8 rounded-lg bg-surface/80 border border-slate-800 p-1 flex items-center justify-center flex-shrink-0">
                            <TeamLogo team={team.team} size="sm" />
                          </div>
                          <div>
                            <span className="font-semibold text-white block leading-tight">{team.team_name}</span>
                            <span className="text-[11px] sm:text-[10px] font-mono text-amber-400 font-semibold">{team.team}</span>
                          </div>
                        </div>
                      </td>
                      <td className="py-3 px-3 text-center font-mono font-bold text-indigo-400 bg-indigo-950/20 text-base">
                        {ens.toFixed(1)}
                      </td>
                      <td className="py-3 px-3 text-center font-mono text-xs text-slate-300">
                        <VariantWinsCell value={bu} ens={ens} reason={team.variantReasons.variant_bottom_up} />
                      </td>
                      <td className="py-3 px-3 text-center font-mono text-xs text-slate-300">
                        <VariantWinsCell value={rapm} ens={ens} reason={team.variantReasons.variant_rapm} />
                      </td>
                      <td className="py-3 px-3 text-center font-mono text-xs text-slate-300">
                        <VariantWinsCell value={sf} ens={ens} reason={team.variantReasons.variant_shot_fatigue} />
                      </td>
                      <td className="py-3 px-3 text-center font-mono text-xs text-slate-300">
                        <VariantWinsCell value={emb} ens={ens} reason={team.variantReasons.variant_embeddings} />
                      </td>
                      <td className="py-3 px-4 text-center">
                        <span
                          className={`inline-block px-2.5 py-0.5 rounded-full text-xs font-bold font-mono ${
                            isHighDivergence
                              ? 'bg-rose-500/20 text-rose-300 border border-rose-500/30'
                              : isModerateDivergence
                              ? 'bg-amber-500/20 text-amber-300 border border-amber-500/30'
                              : 'bg-emerald-500/10 text-emerald-300 border border-emerald-500/20'
                          }`}
                        >
                          {team.spread.toFixed(1)} W
                        </span>
                      </td>
                      <td className="py-3 px-4 text-xs">
                        {team.highestModel && team.lowestModel ? (
                          <div className="flex items-center gap-1.5">
                            <span className="text-emerald-400 font-medium">
                              +{team.highestModel.model.split(' ')[0]} ({team.highestModel.wins.toFixed(1)})
                            </span>
                            <span className="text-slate-500">•</span>
                            <span className="text-rose-400 font-medium">
                              -{team.lowestModel.model.split(' ')[0]} ({team.lowestModel.wins.toFixed(1)})
                            </span>
                          </div>
                        ) : (
                          <span className="text-slate-500 italic">not available: fewer than two variants</span>
                        )}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </div>
      </div>
    </div>
  );
};
