/**
 * Layer 1 — every dataset exists, parses, and satisfies its strict schema.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import {
  DATA_DIR,
  MATCHUPS_DIR,
  EXPECTED_DATA_FILES,
  OPTIONAL_DATA_FILES,
  DATA_MANIFEST_FILE,
  LEAGUE,
  loadAllDatasets,
  readMatchupWeekFile,
} from '../helpers/datasets';
import {
  TeamProjectionSchema,
  PlayerProjectionSchema,
  PlayersSnapshotSchema,
  ModelMetadataSchema,
  ModelDiagnosticsSchema,
  VariantComparisonSchema,
  PostseasonOpsDataSchema,
  CbtLeagueOverviewSchema,
  ClutchCatalogSchema,
  StandardScoresBlockSchema,
  PROJECTION_SS_KEYS,
  PlayerDnaCatalogSchema,
  PlayoffMatchupsCatalogSchema,
  MatchupsIndexSchema,
  MatchupSchema,
  WorldSeriesDataSchema,
} from './schemas';

function formatIssues(issues: z.ZodIssue[], max = 8): string {
  return (
    issues
      .slice(0, max)
      .map((i) => `  • [${i.path.join('.')}] ${i.message} (${i.code})`)
      .join('\n') + (issues.length > max ? `\n  ... and ${issues.length - max} more` : '')
  );
}

function assertValid<T>(schema: z.ZodType<T>, data: unknown, label: string) {
  const result = schema.safeParse(data);
  if (!result.success) {
    throw new Error(
      `${label} failed schema validation (${result.error.issues.length} issue(s)):\n${formatIssues(result.error.issues)}`,
    );
  }
}

describe('JSON data file presence & parseability', () => {
  it.each(EXPECTED_DATA_FILES)('%s exists, is non-empty, and parses as valid JSON', (fileName) => {
    const fullPath = path.join(DATA_DIR, fileName);
    expect(fs.existsSync(fullPath), `Missing data file: ${fullPath}`).toBe(true);
    expect(fs.statSync(fullPath).size, `${fileName} is empty`).toBeGreaterThan(10);
    const raw = fs.readFileSync(fullPath, 'utf-8');
    expect(() => JSON.parse(raw)).not.toThrow();
    expect(raw).not.toMatch(/:\s*NaN\b/);
    expect(raw).not.toMatch(/:\s*-?Infinity\b/);
    expect(raw).not.toMatch(/:\s*"NA"/);
  });

  it('public/data contains no undocumented top-level .json files', () => {
    const onDisk = fs.readdirSync(DATA_DIR).filter((f) => f.endsWith('.json'));
    const allowed = new Set<string>([
      ...EXPECTED_DATA_FILES,
      ...OPTIONAL_DATA_FILES,
      DATA_MANIFEST_FILE,
    ]);
    const orphans = onDisk.filter((f) => !allowed.has(f));
    expect(orphans, `Orphan data files: ${orphans.join(', ')}`).toEqual([]);
  });
});

describe('Strict Zod schema contracts against public/data/*.json', () => {
  it('projections_season_players.standard_scores.json holds one ZS-1 block for the projection keys', () => {
    const doc = JSON.parse(fs.readFileSync(path.join(DATA_DIR, 'projections_season_players.standard_scores.json'), 'utf-8'));
    expect(Object.keys(doc)).toEqual(['standard_scores']);
    const block = StandardScoresBlockSchema.parse(doc.standard_scores);
    expect(Object.keys(block.stats).sort()).toEqual([...PROJECTION_SS_KEYS].sort());
    for (const meta of Object.values(block.stats)) {
      expect(meta.status).toBe('ranked');
      expect(meta.basis).toBe('projection');
    }
  });

  const d = loadAllDatasets();

  it('projections_season_teams.json (30 teams) matches TeamProjectionSchema', () => {
    expect(d.teams).toHaveLength(LEAGUE.TEAM_COUNT);
    assertValid(z.array(TeamProjectionSchema), d.teams, 'projections_season_teams.json');
  });

  it('projections_season_players.json matches PlayerProjectionSchema', () => {
    expect(d.players.length).toBeGreaterThan(500);
    assertValid(
      z.union([z.array(PlayerProjectionSchema), PlayersSnapshotSchema]),
      d.playersRaw,
      'projections_season_players.json',
    );
  });

  it('projections_models_metadata.json matches ModelMetadataSchema', () => {
    assertValid(ModelMetadataSchema, d.metadata, 'projections_models_metadata.json');
  });

  it('projections_diagnostics.json matches ModelDiagnosticsSchema', () => {
    assertValid(ModelDiagnosticsSchema, d.diagnostics, 'projections_diagnostics.json');
  });

  it('variant_comparison.json matches VariantComparisonSchema', () => {
    assertValid(VariantComparisonSchema, d.variantComparison, 'variant_comparison.json');
  });

  it('variant_comparison.json rows are internally consistent and agree with the headline', () => {
    for (const pop of d.variantComparison.populations) {
      const ids = pop.variants.map((v) => v.id);
      expect(new Set(ids).size, `${pop.id}: duplicate variant ids`).toBe(ids.length);
      for (const v of pop.variants) {
        const c = v.classification;
        if (!c || c.games === 0) continue;
        const acc = (c.matrix.tp + c.matrix.tn) / c.games;
        expect(c.metrics.accuracy, `${v.id} accuracy`).toBeCloseTo(acc, 4);
        expect(v.accuracyInterval!.low, `${v.id} interval low`).toBeLessThanOrEqual(c.metrics.accuracy!);
        expect(v.accuracyInterval!.high, `${v.id} interval high`).toBeGreaterThanOrEqual(c.metrics.accuracy!);
      }
      const prod = pop.variants[0].classification;
      if (prod && pop.games === d.diagnostics.totalResolvedGames && pop.note === null) {
        // Same games as the headline: production must grade exactly as published.
        expect(prod.metrics.accuracy).toBe(d.diagnostics.overallAccuracy);
      }
    }
  });

  it('projections_postseason_ops.json matches PostseasonOpsDataSchema', () => {
    assertValid(PostseasonOpsDataSchema, d.postseasonOps, 'projections_postseason_ops.json');
  });

  it('cbt_payroll_sheet.json matches CbtLeagueOverviewSchema', () => {
    assertValid(CbtLeagueOverviewSchema, d.cbtSheet, 'cbt_payroll_sheet.json');
  });

  it('clutch_leverage_metrics.json matches ClutchCatalogSchema', () => {
    assertValid(ClutchCatalogSchema, d.clutch, 'clutch_leverage_metrics.json');
  });

  it('player_dna_profiles.json matches PlayerDnaCatalogSchema', () => {
    assertValid(PlayerDnaCatalogSchema, d.playerDna, 'player_dna_profiles.json');
  });

  it('playoff_series_matchups.json matches PlayoffMatchupsCatalogSchema', () => {
    assertValid(PlayoffMatchupsCatalogSchema, d.playoffSeries, 'playoff_series_matchups.json');
  });

  it('matchups_index.json matches MatchupsIndexSchema', () => {
    assertValid(MatchupsIndexSchema, d.matchupsIndex, 'matchups_index.json');
  });

  it('every matchups/week-NN.json file matches MatchupSchema[] and agrees with matchups_index.json', () => {
    expect(fs.existsSync(MATCHUPS_DIR)).toBe(true);
    for (const slate of d.matchupsIndex.available_weeks) {
      const games = readMatchupWeekFile(slate.week);
      expect(games, `week-${slate.week} game count`).toHaveLength(slate.game_count);
      assertValid(z.array(MatchupSchema), games, `matchups/week-${String(slate.week).padStart(2, '0')}.json`);
    }
  });

  it('world_series.json matches WorldSeriesDataSchema', () => {
    assertValid(WorldSeriesDataSchema, d.worldSeries, 'world_series.json');
  });
});
