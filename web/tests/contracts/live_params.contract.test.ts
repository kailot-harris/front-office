/**
 * live_params.json + team_crosswalk.json contracts (NBA_analytics#350).
 *
 * Both are written every run by tools/export_live_params.R from config.R and
 * R/elo.R objects; the in-game companion reads them so no model constant is
 * typed in TypeScript. These tests check shape and that the published sigma and
 * home-court values equal the config.R lines they come from (read from the
 * file, not re-typed here), and that the crosswalk covers all 30 teams once.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import { DATA_DIR, NBA_TEAMS } from '../helpers/datasets';

const UTC_ISO = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
const read = (f: string) => JSON.parse(fs.readFileSync(path.join(DATA_DIR, f), 'utf-8'));
const CONFIG_R = fs.readFileSync(path.join(process.cwd(), '..', 'config.R'), 'utf-8');
const ELO_R = fs.readFileSync(path.join(process.cwd(), '..', 'R', 'elo.R'), 'utf-8');

/** Value of `NAME <- <number or "string">` in an R source file. */
function rConst(src: string, name: string): number | string {
  const m = src.match(new RegExp(`^${name}\\s*<-\\s*("[^"]*"|[-0-9.]+)`, 'm'));
  if (!m) throw new Error(`${name} not found`);
  return m[1].startsWith('"') ? m[1].slice(1, -1) : Number(m[1]);
}

const finite = z.number().finite();

export const LiveParamsSchema = z
  .object({
    schema_version: z.literal('1.0'),
    generated_at: z.string().regex(UTC_ISO),
    sport: z.literal('nba'),
    season_label: z.string().regex(/^\d{4}-\d{2}$/),
    model_version: z.string().min(1),
    accountability_start_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    win_probability: z
      .object({
        margin_sigma: finite.positive(),
        home_court_points: finite,
        points_per_possession: finite.positive(),
        offensive_rebound_rate: finite.min(0).max(1),
        injury_attenuation: finite.min(0).max(1),
        formula: z.string().min(1),
      })
      .strict(),
    player_values: z
      .object({
        replacement_rapm: finite,
        attenuation: finite.min(0).max(1),
        n_players: z.number().int().nonnegative(),
        source: z.string().min(1),
        by_athlete_id: z.record(
          z
            .object({
              name: z.string().min(1),
              team: z.string().min(1),
              mpg: finite.nonnegative(),
              impact_pts: finite.nonnegative(),
            })
            .strict(),
        ),
      })
      .strict(),
    elo: z
      .object({
        k: finite.positive(),
        home_advantage: finite,
        mean: finite,
        season_carry: finite.min(0).max(1),
        logistic_scale: finite.positive(),
        points_per_margin_point: finite.positive(),
        mov_multiplier: z
          .object({
            offset: finite,
            exponent: finite,
            base: finite,
            elo_diff_coef: finite,
            formula: z.string().min(1),
          })
          .strict(),
      })
      .strict(),
    source_objects: z.record(z.string().regex(/^(config\.R|R\/elo\.R) [A-Z_]+$/)),
  })
  .strict();

export const TeamCrosswalkSchema = z
  .object({
    schema_version: z.literal('1.0'),
    generated_at: z.string().regex(UTC_ISO),
    sport: z.literal('nba'),
    source: z.string().min(1),
    team_count: z.literal(30),
    teams: z
      .array(
        z
          .object({
            team: z.enum(NBA_TEAMS),
            espn_id: z.string().regex(/^\d+$/),
            espn_abbr: z.string().regex(/^[A-Z]{2,4}$/),
            short_display_name: z.string().min(1),
          })
          .strict(),
      )
      .length(30),
  })
  .strict();

describe('live_params.json', () => {
  const lp = read('live_params.json');

  it('matches LiveParamsSchema', () => {
    expect(LiveParamsSchema.safeParse(lp).success).toBe(true);
  });

  it('margin_sigma is 11.8 and equals config.R MARGIN_SIGMA', () => {
    expect(lp.win_probability.margin_sigma).toBe(rConst(CONFIG_R, 'MARGIN_SIGMA'));
    expect(lp.win_probability.margin_sigma).toBe(11.8);
  });

  it('home court and model version equal config.R', () => {
    expect(lp.win_probability.home_court_points).toBe(rConst(CONFIG_R, 'HCA_POINTS'));
    expect(lp.model_version).toBe(rConst(CONFIG_R, 'MODEL_VERSION'));
  });

  it('possession term inputs equal config.R (derived in tools/derive_live_possession.R)', () => {
    expect(lp.win_probability.points_per_possession).toBe(rConst(CONFIG_R, 'LIVE_POINTS_PER_POSSESSION'));
    expect(lp.win_probability.offensive_rebound_rate).toBe(rConst(CONFIG_R, 'LIVE_OFFENSIVE_REBOUND_RATE'));
  });

  it('Elo constants equal R/elo.R', () => {
    expect(lp.elo.k).toBe(rConst(ELO_R, 'ELO_K'));
    expect(lp.elo.home_advantage).toBe(rConst(ELO_R, 'ELO_HOME_ADV'));
    expect(lp.elo.mean).toBe(rConst(ELO_R, 'ELO_MEAN'));
    expect(lp.elo.season_carry).toBe(rConst(ELO_R, 'ELO_CARRY'));
    expect(lp.elo.logistic_scale).toBe(rConst(ELO_R, 'ELO_LOGISTIC_SCALE'));
    expect(lp.elo.points_per_margin_point).toBe(rConst(ELO_R, 'ELO_POINTS_PER_MARGIN_POINT'));
    expect(lp.elo.mov_multiplier.offset).toBe(rConst(ELO_R, 'ELO_MOV_OFFSET'));
    expect(lp.elo.mov_multiplier.exponent).toBe(rConst(ELO_R, 'ELO_MOV_EXPONENT'));
    expect(lp.elo.mov_multiplier.base).toBe(rConst(ELO_R, 'ELO_MOV_BASE'));
    expect(lp.elo.mov_multiplier.elo_diff_coef).toBe(rConst(ELO_R, 'ELO_MOV_ELO_DIFF_COEF'));
  });
});

describe('team_crosswalk.json', () => {
  const cw = read('team_crosswalk.json');
  const teams: Array<Record<string, string>> = cw.teams;

  it('matches TeamCrosswalkSchema', () => {
    expect(TeamCrosswalkSchema.safeParse(cw).success).toBe(true);
  });

  it('covers every NBA team exactly once', () => {
    expect([...teams.map((t) => t.team)].sort()).toEqual([...NBA_TEAMS].sort());
  });

  it('ESPN ids, ESPN abbreviations and nicknames are unique', () => {
    for (const k of ['espn_id', 'espn_abbr', 'short_display_name']) {
      expect(new Set(teams.map((t) => t[k])).size).toBe(30);
    }
  });

  it('agrees with the six known ESPN abbreviation differences', () => {
    const byTeam = Object.fromEntries(teams.map((t) => [t.team, t.espn_abbr]));
    expect(byTeam).toMatchObject({ GSW: 'GS', SAS: 'SA', NYK: 'NY', UTA: 'UTAH', NOP: 'NO', WAS: 'WSH' });
  });
});
