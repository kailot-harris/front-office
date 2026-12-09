import React from 'react';
import { describe, expect, it } from 'vitest';
import { fireEvent, render, screen } from '@testing-library/react';
import { ClassificationPanel } from '@/components/ClassificationPanel';
import { DiagnosticsClient } from '@/components/DiagnosticsClient';
import { MatchupsClient } from '@/components/MatchupsClient';
import { GLOSSARY, GlossaryTerm } from '@/components/GlossaryTerm';
import type { ClassificationReport, ModelDiagnostics, ModelMetadata } from '@/lib/types';
import type { MatchupsPayload } from '@/lib/matchupTypes';

const FIXTURE_REPORT: ClassificationReport = {
  games: 6,
  excluded: 1,
  matrix: { tp: 3, fp: 1, fn: 1, tn: 1 },
  metrics: {
    accuracy: 0.6667,
    precision: 0.75,
    recall: 0.75,
    specificity: 0.5,
    f1: 0.75,
    precisionAwayForecast: 0.5,
  },
  breakdowns: {
    confidence: [
      { label: '50-60%', games: 2, correct: 1, accuracy: 0.5, smallSample: true },
      { label: '60-70%', games: 0, correct: 0, accuracy: null, smallSample: true },
      { label: '70-80%', games: 2, correct: 1, accuracy: 0.5, smallSample: true },
      { label: '80%+', games: 2, correct: 2, accuracy: 1, smallSample: true },
    ],
    side: [
      { label: 'Home team forecast to win', games: 4, correct: 3, accuracy: 0.75, smallSample: true },
      { label: 'Away team forecast to win', games: 2, correct: 1, accuracy: 0.5, smallSample: true },
    ],
    team: [
      { label: 'C', games: 2, correct: 0, accuracy: 0, smallSample: true },
      { label: 'A', games: 4, correct: 3, accuracy: 0.75, smallSample: true },
      { label: 'D', games: 4, correct: 3, accuracy: 0.75, smallSample: true },
      { label: 'B', games: 2, correct: 2, accuracy: 1, smallSample: true },
    ],
    period: [
      { label: 'P1', games: 3, correct: 1, accuracy: 0.3333, smallSample: true },
      { label: 'P2', games: 3, correct: 3, accuracy: 1, smallSample: true },
    ],
  },
};

describe('ClassificationPanel', () => {
  it('renders confusion matrix headings, cells, metrics, excluded count, and breakdowns', () => {
    const { container } = render(
      <ClassificationPanel report={FIXTURE_REPORT} title="Calibration set" />,
    );

    expect(screen.getByText('Calibration set')).toBeInTheDocument();
    expect(screen.getAllByText(/6 games/).length).toBeGreaterThanOrEqual(2);
    expect(screen.getByText(/1 excluded/)).toBeInTheDocument();

    const matrixTable = container.querySelector('table[aria-label*="Confusion matrix"]');
    expect(matrixTable).not.toBeNull();
    expect(matrixTable!.textContent).toContain('Home team forecast to win');
    expect(matrixTable!.textContent).toContain('Away team forecast to win');
    expect(matrixTable!.textContent).toContain('Home team won');
    expect(matrixTable!.textContent).toContain('Away team won');

    const cells = Array.from(matrixTable!.querySelectorAll('tbody td')).map((td) => td.textContent);
    expect(cells.some((c) => c?.includes('3'))).toBe(true);
    expect(cells.filter((c) => c?.includes('1')).length).toBeGreaterThanOrEqual(3);

    expect(screen.getAllByText(/home wins/i).length).toBeGreaterThanOrEqual(1);
    expect(screen.getAllByText('75.0%').length).toBeGreaterThanOrEqual(1);
    expect(screen.getByText('Each game counts for both teams.')).toBeInTheDocument();

    // Empty 60-70% band renders "not available"
    expect(screen.getAllByText('not available').length).toBeGreaterThanOrEqual(1);

    // Every small row shows "small sample" (4 conf + 2 side + 4 team + 2 period = 12 rows)
    expect(screen.getAllByText('small sample').length).toBe(12);
  });

  it('renders "not available" for null metrics and omits "small sample" at 20+ games', () => {
    const oneSided: ClassificationReport = {
      games: 20,
      excluded: 0,
      matrix: { tp: 15, fp: 5, fn: 0, tn: 0 },
      metrics: {
        accuracy: 0.75,
        precision: 0.75,
        recall: 1,
        specificity: 0,
        f1: 0.8571,
        precisionAwayForecast: null,
      },
      breakdowns: {
        confidence: [
          { label: '50-60%', games: 20, correct: 15, accuracy: 0.75, smallSample: false },
          { label: '60-70%', games: 0, correct: 0, accuracy: null, smallSample: true },
          { label: '70-80%', games: 0, correct: 0, accuracy: null, smallSample: true },
          { label: '80%+', games: 0, correct: 0, accuracy: null, smallSample: true },
        ],
        side: [
          { label: 'Home team forecast to win', games: 20, correct: 15, accuracy: 0.75, smallSample: false },
          { label: 'Away team forecast to win', games: 0, correct: 0, accuracy: null, smallSample: true },
        ],
        team: [
          { label: 'NY', games: 20, correct: 15, accuracy: 0.75, smallSample: false },
          { label: 'MIN', games: 20, correct: 15, accuracy: 0.75, smallSample: false },
        ],
        period: [{ label: '2026', games: 20, correct: 15, accuracy: 0.75, smallSample: false }],
      },
    };

    render(<ClassificationPanel report={oneSided} title="Live forecast log" />);
    expect(screen.getAllByText('not available').length).toBeGreaterThanOrEqual(1);
    expect(screen.getAllByText('small sample').length).toBe(4);
  });

  it('renders "not yet available" when report is undefined', () => {
    render(<ClassificationPanel report={undefined} title="Live forecast log" />);
    expect(screen.getByText('Live forecast log')).toBeInTheDocument();
    expect(screen.getByText(/not yet available/i)).toBeInTheDocument();
  });
});

describe('Classification glossary entries', () => {
  it.each(['precision', 'recall', 'specificity', 'F1', 'confusion matrix'])(
    'defines %s and opens popover on click',
    (term) => {
      expect(GLOSSARY[term]).toBeTruthy();
      render(<GlossaryTerm term={term} />);
      const btn = screen.getByRole('button', { name: new RegExp(`what does ${term} mean`, 'i') });
      fireEvent.click(btn);
      expect(screen.getByRole('tooltip')).toBeInTheDocument();
    },
  );
});

describe('DiagnosticsClient & MatchupsClient classification wiring', () => {
  it('DiagnosticsClient renders separate Calibration set and Live forecast log panels', () => {
    const calibReport: ClassificationReport = {
      ...FIXTURE_REPORT,
      games: 24,
      excluded: 0,
      matrix: { tp: 10, fp: 4, fn: 4, tn: 6 },
    };
    const diagnostics: ModelDiagnostics = {
      generated_at: '2026-11-06T19:49:32Z',
      totalResolvedGames: 24,
      overallAccuracy: 0.6667,
      brierScore: 0.221,
      brierSkillScore: 0.116,
      logLoss: 0.6432,
      homeWinRate: 0.5833,
      calibration: [
        { bin: '50-60%', midpoint: 0.55, count: 12, meanPredictedProb: 0.55, empiricalWinRate: 0.58 },
        { bin: '60-70%', midpoint: 0.65, count: 12, meanPredictedProb: 0.65, empiricalWinRate: 0.67 },
      ],
      accuracyDrift: [{ season: '2025', games: 24, accuracy: 0.6667, brierScore: 0.221 }],
      residualDistribution: [{ bucket: '-0.2 to 0.2', count: 16, label: 'Well Calibrated' }],
      classification: calibReport,
      liveForecast: {
        totalResolvedGames: 6,
        overallAccuracy: 0.6667,
        classification: FIXTURE_REPORT,
      },
    };
    const metadata: ModelMetadata = {
      schema_version: '1.0',
      pipeline_stage: 'season_long_projections',
      generated_at: '2026-11-06T19:49:32Z',
      season: 2026,
      n_simulations: 1000,
      margin_sigma: 14,
      home_court_advantage: 2.4,
      total_schedule_games: 330,
      teams_count: 15,
      players_count: 180,
      models: {
        ensemble: { name: 'Ensemble', weights: { variant_bottom_up: 1 }, description: 'Test ensemble' },
        variant_bottom_up: { name: 'BU', weight: 0.35, description: 'BU model' },
        variant_rapm: { name: 'RAPM', weight: 0.25, description: 'RAPM model' },
        variant_shot_fatigue: { name: 'Shot', weight: 0.2, description: 'Shot model' },
        variant_embeddings: { name: 'Emb', weight: 0.2, description: 'Emb model' },
      },
    };

    render(<DiagnosticsClient diagnostics={diagnostics} metadata={metadata} />);
    expect(screen.getByText('Calibration set')).toBeInTheDocument();
    expect(screen.getByText('Live forecast log')).toBeInTheDocument();
    expect(screen.getByLabelText('Confusion matrix for Calibration set')).toBeInTheDocument();
    expect(screen.getByLabelText('Confusion matrix for Live forecast log')).toBeInTheDocument();
    expect(screen.queryByText(/30 games/)).toBeNull();
  });

  it('MatchupsClient displays season and week classification counts, metrics, and small sample badge from payload', () => {
    const payload: MatchupsPayload = {
      season: 2026,
      generated_at: '2026-11-06T17:21:08Z',
      season_start: '2026-05-08',
      season_end: '2026-10-31',
      active_week: 2,
      available_weeks: [1, 2],
      summary: {
        total_games: 8,
        completed_games: 8,
        pending_games: 0,
        graded_games: 6,
        correct_games: 4,
        accuracy_pct: 66.7,
        graded_games_available: true,
        grading_state: 'partial',
        played_without_logged_prediction: 2,
        classification: FIXTURE_REPORT,
      },
      provenance: {
        logged_predictions_in_window: 6,
        logged_predictions_matched: 6,
        logged_predictions_unmatched: 0,
        log_match_pct: 100,
        games_with_logged_prediction: 6,
        hca_points: 2.4,
        margin_sigma: 14,
        ratings_source: 'projected_wnba_standings.rds',
        basis_counts: { logged_model: 6 },
      },
      weeks: [
        {
          week: 1,
          start_date: '2026-05-08',
          end_date: '2026-05-14',
          season_types: ['regular'],
          total_games: 2,
          completed_games: 2,
          pending_games: 0,
          graded_games: 0,
          correct_games: null,
          accuracy_pct: null,
          classification: {
            games: 0,
            excluded: 0,
            matrix: { tp: 0, fp: 0, fn: 0, tn: 0 },
            metrics: {
              accuracy: null,
              precision: null,
              recall: null,
              specificity: null,
              f1: null,
              precisionAwayForecast: null,
            },
            breakdowns: {
              confidence: [
                { label: '50-60%', games: 0, correct: 0, accuracy: null, smallSample: true },
                { label: '60-70%', games: 0, correct: 0, accuracy: null, smallSample: true },
                { label: '70-80%', games: 0, correct: 0, accuracy: null, smallSample: true },
                { label: '80%+', games: 0, correct: 0, accuracy: null, smallSample: true },
              ],
              side: [
                { label: 'Home team forecast to win', games: 0, correct: 0, accuracy: null, smallSample: true },
                { label: 'Away team forecast to win', games: 0, correct: 0, accuracy: null, smallSample: true },
              ],
              team: [],
              period: [],
            },
          },
        },
        {
          week: 2,
          start_date: '2026-05-15',
          end_date: '2026-05-21',
          season_types: ['regular'],
          total_games: 6,
          completed_games: 6,
          pending_games: 0,
          graded_games: 6,
          correct_games: 4,
          accuracy_pct: 66.7,
          classification: FIXTURE_REPORT,
        },
      ],
      matchups: [],
    };

    render(<MatchupsClient data={payload} />);
    const seasonBox = screen.getByTestId('season-classification-summary');
    expect(seasonBox).toHaveTextContent('Season classification (home wins)');
    expect(seasonBox).toHaveTextContent('TP 3 · FP 1 · FN 1 · TN 1');
    expect(seasonBox).toHaveTextContent('75.0%');
    expect(seasonBox).toHaveTextContent('50.0%');
    expect(seasonBox).toHaveTextContent('small sample');

    const weekBox = screen.getByTestId('week-classification-summary');
    expect(weekBox).toHaveTextContent('Week 2 classification (home wins)');
    expect(weekBox).toHaveTextContent('TP 3 · FP 1 · FN 1 · TN 1');
    expect(weekBox).toHaveTextContent('small sample');
  });
});
