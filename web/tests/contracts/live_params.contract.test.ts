/**
 * In-game companion inputs contract (NFL_analytics#268).
 *
 * public/data/live_params.json and public/data/nfl_team_crosswalk.json are
 * written by export_live_params.R (pipeline Stage 14.0b). The live layer reads
 * its model constants from live_params.json (no literals in TypeScript) and
 * joins ESPN's scoreboard to the pipeline's game_id through the crosswalk.
 * Checks: the shapes (.strict()), every constant equals config.R (read from
 * config.R, never retyped here), all 32 teams once, every scheduled game mapped
 * on both sides, and the manifest / publish-gate registration.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import { z } from 'zod';
import { DATA_MANIFEST_FILE, LIVE_PARAMS_FILE, REPO_WEB_ROOT, TEAM_CROSSWALK_FILE, loadRaw } from '../helpers/datasets';

const isoZ = z.string().regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/);
const num = z.number().finite();

export const LiveParamsSchema = z
  .object({
    generated_at: isoZ,
    schema_version: z.literal(1),
    sport: z.literal('nfl'),
    season: z.number().int(),
    model_version: z.string().min(1),
    model: z.object({ id: z.string().min(1), code_commit: z.string().regex(/^[0-9a-f]{40}$/).nullable() }).strict(),
    win_probability: z
      .object({ margin_sigma: num.positive(), home_field_advantage_pts: num, formula: z.string().min(1) })
      .strict(),
    elo: z
      .object({
        k_factor: num.positive(),
        home_field_advantage_elo: num,
        mov_multiplier_c: num.positive(),
        elo_points_per_margin_pt: num.positive(),
        initial_rating: num.positive(),
        season_carryover: num.min(0).max(1),
        mov_multiplier_formula: z.string().min(1),
        update_formula: z.string().min(1),
      })
      .strict(),
    qb_injury_rating_penalty_pts: num,
    game_minutes: num.positive(),
    // #306: the date the public accountability bar starts grading from.
    accountability_start_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
    sources: z.record(z.string().min(1)),
  })
  .strict();

const teamRow = z
  .object({
    nflverse_abbr: z.string().regex(/^[A-Z]{2,3}$/),
    espn_abbr: z.string().regex(/^[A-Z]{2,3}$/),
    espn_team_id: z.string().regex(/^\d+$/),
    team_name: z.string().min(1),
  })
  .strict();

const gameRow = z
  .object({
    game_id: z.string().regex(/^\d{4}_\d{2}_[A-Z]{2,3}_[A-Z]{2,3}$/),
    espn_event_id: z.string().regex(/^\d+$/),
    week: z.number().int().min(1),
    home_team: z.string(),
    away_team: z.string(),
    home_espn_abbr: z.string(),
    away_espn_abbr: z.string(),
    home_espn_team_id: z.string().regex(/^\d+$/),
    away_espn_team_id: z.string().regex(/^\d+$/),
  })
  .strict();

export const TeamCrosswalkSchema = z
  .object({
    generated_at: isoZ,
    schema_version: z.literal(1),
    sport: z.literal('nfl'),
    season: z.number().int(),
    team_count: z.literal(32),
    source: z.object({ teams: z.string(), schedule: z.string() }).strict(),
    teams: z.array(teamRow).length(32),
    schedule_check: z
      .object({
        season: z.number().int(),
        games_checked: z.number().int().min(1),
        unmapped_games: z.array(z.string()).length(0),
        passed: z.literal(true),
      })
      .strict(),
    games: z.array(gameRow).min(1),
  })
  .strict();

type LiveParams = z.infer<typeof LiveParamsSchema>;
type TeamCrosswalk = z.infer<typeof TeamCrosswalkSchema>;

const issues = (r: z.SafeParseReturnType<unknown, unknown>) =>
  r.success ? [] : r.error.issues.slice(0, 10).map((i) => `${i.path.join('.')}: ${i.message}`);

// config.R is the single source of every constant; read it, never retype it.
const ROOT = path.resolve(REPO_WEB_ROOT, '..');
const configText = fs.readFileSync(path.join(ROOT, 'config.R'), 'utf-8');
const eloText = fs.readFileSync(path.join(ROOT, 'tools', 'elo_model.R'), 'utf-8');
function rNumber(text: string, name: string): number {
  const m = text.match(new RegExp(`^${name}\\s*<-\\s*([0-9.]+)\\s*(?:/\\s*([0-9.]+))?L?`, 'm'));
  if (!m) throw new Error(`${name} not found`);
  return m[2] ? Number(m[1]) / Number(m[2]) : Number(m[1]);
}
function rString(text: string, name: string): string {
  const m = text.match(new RegExp(`^${name}\\s*<-\\s*"([^"]*)"`, 'm'));
  if (!m) throw new Error(`${name} not found`);
  return m[1];
}
function rVector(block: string, col: string): string[] {
  const m = block.match(new RegExp(`${col}\\s*=\\s*c\\(([^)]*)\\)`));
  if (!m) throw new Error(`${col} not found in NFL_ESPN_TEAM_CROSSWALK`);
  return [...m[1].matchAll(/"([^"]*)"/g)].map((x) => x[1]);
}

const lp = loadRaw(LIVE_PARAMS_FILE) as LiveParams;
const xw = loadRaw(TEAM_CROSSWALK_FILE) as TeamCrosswalk;

describe('live_params.json', () => {
  it('matches the schema', () => {
    expect(issues(LiveParamsSchema.safeParse(lp))).toEqual([]);
  });

  it('sigma and home advantage equal config.R (sigma 12.6)', () => {
    expect(lp.win_probability.margin_sigma).toBe(rNumber(configText, 'NFL_MARGIN_SIGMA'));
    expect(lp.win_probability.margin_sigma).toBe(12.6);
    expect(lp.win_probability.home_field_advantage_pts).toBe(rNumber(configText, 'NFL_HCA'));
  });

  it('Elo constants equal config.R / tools/elo_model.R', () => {
    expect(lp.elo.k_factor).toBe(rNumber(configText, 'ELO_K_FACTOR'));
    expect(lp.elo.home_field_advantage_elo).toBe(rNumber(eloText, 'ELO_HCA_POINTS'));
    expect(lp.elo.mov_multiplier_c).toBe(rNumber(eloText, 'ELO_MOV_C'));
    expect(lp.elo.elo_points_per_margin_pt).toBe(rNumber(eloText, 'ELO_POINTS_PER_MARGIN_PT'));
    expect(lp.elo.initial_rating).toBe(rNumber(eloText, 'ELO_INITIAL_RATING'));
    expect(lp.elo.season_carryover).toBeCloseTo(rNumber(eloText, 'ELO_SEASON_CARRYOVER'), 12);
  });

  it('model version, QB penalty, game minutes and season equal config.R', () => {
    const id = rString(configText, 'NFL_PREGAME_MODEL_ID');
    expect(lp.model.id).toBe(id);
    expect(lp.model_version.startsWith(id)).toBe(true);
    expect(lp.qb_injury_rating_penalty_pts).toBe(rNumber(configText, 'QB_INJURY_RATING_PENALTY_PTS'));
    expect(lp.game_minutes).toBe(rNumber(configText, 'NFL_GAME_MINUTES'));
    expect(lp.season).toBe(rNumber(configText, 'CURRENT_SEASON'));
    expect(lp.schema_version).toBe(rNumber(configText, 'LIVE_PARAMS_SCHEMA_VERSION'));
  });

  it('names a source for every exported constant', () => {
    for (const k of ['margin_sigma', 'home_field_advantage_pts', 'k_factor', 'home_field_advantage_elo', 'mov_multiplier_c',
      'elo_points_per_margin_pt', 'initial_rating', 'season_carryover', 'qb_injury_rating_penalty_pts', 'game_minutes', 'model_id']) {
      expect(lp.sources[k], k).toMatch(/^(config\.R|tools\/elo_model\.R) [A-Z_]+$/);
    }
  });
});

describe('nfl_team_crosswalk.json', () => {
  it('matches the schema', () => {
    expect(issues(TeamCrosswalkSchema.safeParse(xw))).toEqual([]);
  });

  it('equals config.R NFL_ESPN_TEAM_CROSSWALK and covers every NFL_TEAMS team once', () => {
    const start = configText.indexOf('NFL_ESPN_TEAM_CROSSWALK <- data.frame(');
    const block = configText.slice(start, configText.indexOf('stringsAsFactors', start));
    const nfl = rVector(block, 'nflverse_abbr');
    const espn = rVector(block, 'espn_abbr');
    const ids = rVector(block, 'espn_team_id');
    expect(xw.teams.map((t) => [t.nflverse_abbr, t.espn_abbr, t.espn_team_id])).toEqual(nfl.map((n, i) => [n, espn[i], ids[i]]));
    const teamsBlock = configText.slice(configText.indexOf('NFL_TEAMS <- c('), configText.indexOf('NFL_TEAM_COUNT <-'));
    const nflTeams = [...teamsBlock.matchAll(/^\s+([A-Z]{2,3})\s*=/gm)].map((m) => m[1]);
    expect(nflTeams).toHaveLength(32);
    expect([...nfl].sort()).toEqual([...nflTeams].sort());
    for (const col of [nfl, espn, ids]) expect(new Set(col).size).toBe(32);
  });

  it('maps every scheduled game on both sides to the crosswalk, with a unique ESPN event id', () => {
    const byNfl = new Map(xw.teams.map((t) => [t.nflverse_abbr, t]));
    expect(xw.games).toHaveLength(xw.schedule_check.games_checked);
    for (const g of xw.games) {
      const h = byNfl.get(g.home_team);
      const a = byNfl.get(g.away_team);
      expect(h, `${g.game_id} home`).toBeDefined();
      expect(a, `${g.game_id} away`).toBeDefined();
      expect([g.home_espn_team_id, g.home_espn_abbr]).toEqual([h!.espn_team_id, h!.espn_abbr]);
      expect([g.away_espn_team_id, g.away_espn_abbr]).toEqual([a!.espn_team_id, a!.espn_abbr]);
    }
    expect(new Set(xw.games.map((g) => g.espn_event_id)).size).toBe(xw.games.length);
    expect(new Set(xw.games.map((g) => g.game_id)).size).toBe(xw.games.length);
  });

  it('covers every game of the published season schedule (matchups_current_week.json)', () => {
    const m = loadRaw('matchups_current_week.json') as { matchups: { game_id: string; season: number }[] };
    const ids = new Set(xw.games.map((g) => g.game_id));
    const missing = m.matchups.filter((g) => g.season === xw.season && !ids.has(g.game_id)).map((g) => g.game_id);
    expect(missing).toEqual([]);
  });
});

describe('registration', () => {
  it('both files are in data_manifest.json as live, built by export_live_params.R', () => {
    const man = loadRaw(DATA_MANIFEST_FILE) as { datasets: Record<string, { builder: string; lifecycle?: string }> };
    for (const f of [LIVE_PARAMS_FILE, TEAM_CROSSWALK_FILE]) {
      expect(man.datasets[f]?.builder, f).toBe('export_live_params.R');
      expect(man.datasets[f]?.lifecycle, f).toBe('live');
    }
  });

  it('both files are publish-gate members (WEB_DATA_FILES) and a pipeline stage output', () => {
    const gate = configText.slice(configText.indexOf('WEB_DATA_FILES <- c('));
    const gateBlock = gate.slice(0, gate.indexOf(')'));
    expect(gateBlock).toContain('WEB_JSON_LIVE_PARAMS');
    expect(gateBlock).toContain('WEB_JSON_TEAM_CROSSWALK');
    const pipeline = fs.readFileSync(path.join(ROOT, 'run_full_pipeline.R'), 'utf-8');
    expect(pipeline).toContain('run_stage("export_live_params.R"');
    expect(pipeline).toContain('output = WEB_LIVE_LAYER_FILES');
  });

  it('carries no betting vocabulary', () => {
    for (const f of [LIVE_PARAMS_FILE, TEAM_CROSSWALK_FILE]) {
      const raw = JSON.stringify(loadRaw(f));
      expect(raw, f).not.toMatch(/\b(odds|spreads?|wagers?|stakes?|moneyline|parlay|sportsbook|over_under)\b/i);
    }
  });
});
