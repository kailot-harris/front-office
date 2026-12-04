import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { classifySlate } from '@/lib/classifySlate';
import type { MatchupsDataset } from '@/lib/types';
import { ClassificationSchema, diagnosticsDatasetSchema, modelTrackRecordSchema } from './schemas';

interface FixtureRow {
  p_home: number;
  home_won: number | null;
  home_team: string;
  away_team: string;
  period: string;
}

const FIXTURE_PATH = path.resolve(
  __dirname,
  '../../../tests/fixtures/classification_fixture.json',
);

const MATCHUPS_PATH = path.resolve(
  __dirname,
  '../../public/data/matchups_current_week.json',
);

const DIAGNOSTICS_PATH = path.resolve(
  __dirname,
  '../../public/data/model_diagnostics.json',
);

describe('classifySlate', () => {
  it('matches the shared 7-row fixture matrix and four metrics while excluding ties', () => {
    const raw = JSON.parse(fs.readFileSync(FIXTURE_PATH, 'utf-8')) as FixtureRow[];
    const rows = raw.map((r) => {
      if (r.home_won === null) {
        return {
          is_completed: true,
          home_score: 20,
          away_score: 20,
          prediction_correct: null,
        };
      }
      const won = r.home_won === 1;
      return {
        is_completed: true,
        home_score: won ? 24 : 17,
        away_score: won ? 17 : 24,
        prediction_correct: (r.p_home >= 0.5) === won,
      };
    });

    const res = classifySlate(rows);
    expect(res.games).toBe(6);
    expect(res.excluded).toBe(1);
    expect(res.matrix).toEqual({ tp: 3, fp: 1, fn: 1, tn: 1 });
    expect(res.metrics).toEqual({
      precision: 0.75,
      recall: 0.75,
      specificity: 0.5,
      f1: 0.75,
    });
  });

  it('skips pending games without counting them as excluded and handles ties and empty input', () => {
    const empty = classifySlate([]);
    expect(empty).toEqual({
      games: 0,
      excluded: 0,
      matrix: { tp: 0, fp: 0, fn: 0, tn: 0 },
      metrics: { precision: null, recall: null, specificity: null, f1: null },
    });

    const pendingAndTie = classifySlate([
      { is_completed: false, home_score: null, away_score: null, prediction_correct: null },
      { is_completed: true, home_score: 27, away_score: 27, prediction_correct: false },
    ]);
    expect(pendingAndTie.games).toBe(0);
    expect(pendingAndTie.excluded).toBe(1);
    expect(pendingAndTie.metrics).toEqual({
      precision: null,
      recall: null,
      specificity: null,
      f1: null,
    });
  });

  it('reconciles with every published week in matchups_current_week.json', () => {
    const dataset = JSON.parse(fs.readFileSync(MATCHUPS_PATH, 'utf-8')) as MatchupsDataset;
    for (const wk of dataset.available_weeks) {
      const weekRows = dataset.matchups.filter((m) => m.week === wk);
      const completed = weekRows.filter((m) => m.is_completed === true);
      const ties = completed.filter(
        (m) => m.home_score != null && m.away_score != null && m.home_score === m.away_score,
      );
      const nonTieCorrect = completed.filter(
        (m) =>
          m.home_score != null &&
          m.away_score != null &&
          m.home_score !== m.away_score &&
          m.prediction_correct === true,
      ).length;

      const res = classifySlate(weekRows);
      expect(res.games + res.excluded).toBe(completed.length);
      expect(res.excluded).toBe(ties.length);
      expect(res.matrix.tp + res.matrix.tn).toBe(nonTieCorrect);
    }
  });
});

describe('ClassificationSchema strictness', () => {
  const validReport = {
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
      ],
      period: [
        { label: 'Week 1', games: 3, correct: 1, accuracy: 0.3333, smallSample: true },
      ],
    },
  };

  it('accepts a valid ClassificationReport inside modelTrackRecordSchema and rejects top-level classification', () => {
    expect(ClassificationSchema.safeParse(validReport).success).toBe(true);
    expect(
      modelTrackRecordSchema.safeParse({
        n_games: 7,
        accuracy: 66.7,
        brier: 0.21,
        logloss: 0.6,
        classification: validReport,
      }).success,
    ).toBe(true);

    const diag = JSON.parse(fs.readFileSync(DIAGNOSTICS_PATH, 'utf-8')) as Record<string, unknown>;
    expect(diagnosticsDatasetSchema.safeParse(diag).success).toBe(true);
    expect(
      diagnosticsDatasetSchema.safeParse({ ...diag, classification: validReport }).success,
    ).toBe(false);
  });

  it('rejects "NA" strings, empty objects, extra keys, and matrix mismatches', () => {
    const withNa = structuredClone(validReport) as unknown as Record<string, unknown>;
    ((withNa.metrics as Record<string, unknown>).precision) = 'NA';
    expect(ClassificationSchema.safeParse(withNa).success).toBe(false);

    expect(ClassificationSchema.safeParse({}).success).toBe(false);

    const withExtra = { ...validReport, extraKey: true };
    expect(ClassificationSchema.safeParse(withExtra).success).toBe(false);

    const badSum = { ...validReport, games: 99 };
    expect(ClassificationSchema.safeParse(badSum).success).toBe(false);
  });
});
