import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { classifySlate } from '@/lib/classifySlate';
import { ClassificationSchema, ModelDiagnosticsSchema } from '../contracts/schemas';
import { DATA_DIR, readJsonFile, readMatchupWeekFile } from '../helpers/datasets';
import type { MatchupsIndex } from '@/lib/matchupTypes';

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

describe('classifySlate', () => {
  it('matches the shared 7-row fixture matrix and four metrics while excluding ties', () => {
    const raw = JSON.parse(fs.readFileSync(FIXTURE_PATH, 'utf-8')) as FixtureRow[];
    const rows = raw.map((r) => {
      if (r.home_won === null) {
        return {
          is_completed: true,
          home_score: 4,
          away_score: 4,
          prediction_correct: null,
        };
      }
      const won = r.home_won === 1;
      return {
        is_completed: true,
        home_score: won ? 5 : 2,
        away_score: won ? 2 : 5,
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
      { is_completed: true, home_score: 3, away_score: 3, prediction_correct: null },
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

  it('matches graded_count and correct_count across every published slate in web/public/data/', () => {
    const index = readJsonFile<MatchupsIndex>('matchups_index.json');
    expect(index.available_weeks.length).toBeGreaterThan(0);

    for (const slate of index.available_weeks) {
      const rows = readMatchupWeekFile(slate.week);
      const res = classifySlate(rows);
      expect(res.games, `week-${slate.week} games === graded_count`).toBe(slate.graded_count);
      expect(
        res.matrix.tp + res.matrix.tn,
        `week-${slate.week} tp + tn === correct_count`,
      ).toBe(slate.correct_count);
    }
  });
});

describe('ClassificationSchema & ModelDiagnosticsSchema strictness', () => {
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
      team: [{ label: 'C', games: 2, correct: 0, accuracy: 0, smallSample: true }],
      period: [{ label: 'P1', games: 3, correct: 1, accuracy: 0.3333, smallSample: true }],
    },
  };

  it('accepts a valid ClassificationReport standalone and on ModelDiagnosticsSchema', () => {
    expect(ClassificationSchema.safeParse(validReport).success).toBe(true);

    const published = JSON.parse(
      fs.readFileSync(path.join(DATA_DIR, 'projections_diagnostics.json'), 'utf-8'),
    ) as Record<string, unknown>;
    expect(ModelDiagnosticsSchema.safeParse(published).success).toBe(true);
    expect(
      ModelDiagnosticsSchema.safeParse({ ...published, classification: validReport }).success,
    ).toBe(true);
  });

  it('rejects "NA" strings, empty objects, extra keys, and matrix mismatches', () => {
    const withNa = structuredClone(validReport) as unknown as Record<string, unknown>;
    (withNa.metrics as Record<string, unknown>).precision = 'NA';
    expect(ClassificationSchema.safeParse(withNa).success).toBe(false);

    expect(ClassificationSchema.safeParse({}).success).toBe(false);

    const withExtra = { ...validReport, extraKey: true };
    expect(ClassificationSchema.safeParse(withExtra).success).toBe(false);

    const badSum = { ...validReport, games: 99 };
    expect(ClassificationSchema.safeParse(badSum).success).toBe(false);

    const published = JSON.parse(
      fs.readFileSync(path.join(DATA_DIR, 'projections_diagnostics.json'), 'utf-8'),
    ) as Record<string, unknown>;
    expect(
      ModelDiagnosticsSchema.safeParse({ ...published, classification: withExtra }).success,
    ).toBe(false);
  });
});
