/**
 * Issue #283: the contracts accept the null cases and flags the simulators now
 * publish instead of stand-ins, and still reject the stand-ins themselves.
 */
import { describe, it, expect } from 'vitest';
import {
  TeamProjectionSchema,
  PlayerProjectionSchema,
  ModelMetadataSchema,
  TeamPlayoffProfileSchema,
} from './schemas';
import { loadAllDatasets } from '../helpers/datasets';

const { teams, players, metadata, playoffSeries } = loadAllDatasets();

const nullVariant = (prefix: string, reason: string) => ({
  [`${prefix}_mean_wins`]: null,
  [`${prefix}_median_wins`]: null,
  [`${prefix}_sd_wins`]: null,
  [`${prefix}_p10`]: null,
  [`${prefix}_p25`]: null,
  [`${prefix}_p50`]: null,
  [`${prefix}_p75`]: null,
  [`${prefix}_p90`]: null,
  [`${prefix}_playoff_prob`]: null,
  [`${prefix}_title_prob`]: null,
  [`${prefix}_unavailable_reason`]: reason,
});

describe('simulator stand-ins (#283): contracts accept null cases and flags', () => {
  it('TeamProjectionSchema accepts a variant published as null with a reason', () => {
    const t = { ...teams[0], ...nullVariant('variant_rapm', 'rapm_ratings.rds missing') };
    expect(TeamProjectionSchema.safeParse(t).success).toBe(true);
  });

  it('every committed team row carries the four unavailable_reason fields', () => {
    for (const t of teams) {
      for (const k of ['variant_bottom_up', 'variant_rapm', 'variant_shot_fatigue', 'variant_embeddings']) {
        expect(Object.prototype.hasOwnProperty.call(t, `${k}_unavailable_reason`), `${t.team} ${k}`).toBe(true);
      }
    }
  });

  it('PlayerProjectionSchema accepts null position and player_id, and rejects a synthetic id', () => {
    expect(PlayerProjectionSchema.safeParse({ ...players[0], position: null, player_id: null }).success).toBe(true);
    expect(PlayerProjectionSchema.safeParse({ ...players[0], player_id: 'BOS_3' }).success).toBe(false);
  });

  it('ModelMetadataSchema accepts a variant that did not run and per-team ensemble overrides', () => {
    const m = {
      ...metadata,
      players_count: 0,
      players_unavailable: [{ team: 'BOS', reason: 'no player with real box-score production' }],
      models: {
        ...metadata.models,
        ensemble: {
          ...metadata.models.ensemble,
          team_overrides: {
            BOS: {
              weights: { variant_bottom_up: 0.4667, variant_shot_fatigue: 0.2667, variant_embeddings: 0.2667 },
              left_out: { variant_rapm: 'only 3 RAPM-rated player(s) on the team; 5 needed' },
            },
          },
        },
        variant_embeddings: {
          name: 'Style Latent Embeddings (not run)',
          weight: 0,
          description: 'Not run: team_similarity_matrix.csv missing.',
          available: false,
          teams_available: 0,
          teams_unavailable: ['BOS'],
          unavailable_reason: 'team_similarity_matrix.csv missing',
          input_provenance: 'missing',
        },
      },
    };
    const res = ModelMetadataSchema.safeParse(m);
    expect(res.success, JSON.stringify(res.success ? '' : res.error.issues.slice(0, 3))).toBe(true);
  });

  it('committed metadata states each variant\'s availability (schema 1.3)', () => {
    expect(metadata.schema_version).toBe('1.3');
    for (const k of ['variant_bottom_up', 'variant_rapm', 'variant_shot_fatigue', 'variant_embeddings'] as const) {
      expect(typeof metadata.models[k].available, k).toBe('boolean');
    }
    expect(Array.isArray(metadata.players_unavailable)).toBe(true);
  });

  it('TeamPlayoffProfileSchema accepts a filled-input flag and null position/playerId, and rejects an unknown fill', () => {
    const p0 = Object.values(playoffSeries.teams)[0];
    const flagged = {
      ...p0,
      tacticalInputsFilled: { clutchExecution: 'league_median', perimeterCreation: 'unweighted_mean' },
      rotation: p0.rotation.map((r, i) => (i === 0 ? { ...r, position: null, playerId: null } : r)),
    };
    expect(TeamPlayoffProfileSchema.safeParse(flagged).success).toBe(true);
    expect(
      TeamPlayoffProfileSchema.safeParse({ ...p0, tacticalInputsFilled: { clutchExecution: 'guess' } }).success,
    ).toBe(false);
  });

  it('every committed playoff profile carries tacticalInputsFilled', () => {
    for (const p of Object.values(playoffSeries.teams)) {
      expect(p.tacticalInputsFilled, p.teamAbbr).toBeDefined();
    }
  });
});
