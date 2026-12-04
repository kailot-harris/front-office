/**
 * Rotation analysis JSON contract invariants (NBA_analytics#295, epic #294).
 *
 * The checks a zod schema cannot express (docs/rotations_contract.md,
 * "Invariants"). Each checker returns a list of violations (empty = pass) so the
 * fixture suite (rotations.contract.test.ts), the real-file runner
 * (rotation-files.test.ts, NBA_analytics#299) and the publish gate (R6, #305)
 * share one set of rules.
 */
import { ROTATION_STAT_KEYS } from './schemas';
import type {
  RotationCardsFile,
  RotationEstimatesFile,
  RotationIndex,
  RotationLeagueEstimatesFile,
  RotationMapFile,
  RotationStatCategory,
  RotationStatKey,
  RotationStintsFile,
} from '@/lib/types';

// Mirrors the ROTATION_* block in config.R. ROTATION_PILOT_TEAMS: the teams
// with live rotation pages, all 30 (ROTATION_ALL_TEAMS order).
export const ROTATION_PILOT_TEAMS = [
  'ATL', 'BOS', 'BKN', 'CHA', 'CHI', 'CLE', 'DAL', 'DEN', 'DET', 'GSW',
  'HOU', 'IND', 'LAC', 'LAL', 'MEM', 'MIA', 'MIL', 'MIN', 'NOP', 'NYK',
  'OKC', 'ORL', 'PHI', 'PHX', 'POR', 'SAC', 'SAS', 'TOR', 'UTA', 'WAS',
];
export const ROTATION_FLOOR_MINUTES_MIN = 100;
export const ROTATION_FDR_Q = 0.1;
export const ROTATION_BOOTSTRAP_N = 1000;
export const ROTATION_MAX_CARDS = 9; // every card is an Impact finding (#317)
export const ROTATION_MAX_CARDS_PER_PAIR = 3;
// ROTATION_ESTIMATE_MINUTES_OPTIONS / _DEFAULT in config.R (ranked estimates).
export const ROTATION_ESTIMATE_MINUTES_OPTIONS = [100, 250, 450];
export const ROTATION_ESTIMATE_MINUTES_DEFAULT = 250;
export const ROTATION_LEAGUE_TOP_N = 8;
// ROTATION_STAT_CATEGORY_<STAT> in config.R (#317). Only Impact stats are
// tested and carded; Style stats stay in the explorer.
export const ROTATION_STAT_CATEGORY: Record<RotationStatKey, RotationStatCategory> = {
  net_rating: 'impact',
  off_rating: 'impact',
  def_rating: 'impact',
  ast_rate: 'style',
  ts_pct: 'impact',
  shot_mix: 'style',
  tov_rate: 'impact',
  oreb_rate: 'impact',
  dreb_rate: 'impact',
  usage: 'style',
  opp_efg_pct: 'impact',
};
export const REGULATION_MINUTES = 48;
export const OT_MINUTES = 5;
export const MINUTE_TOL = 0.01;
export const SHARE_TOL = 0.01;

export const gameMinutes = (periods: number) => REGULATION_MINUTES + OT_MINUTES * (periods - 4);
export const pairKey = (a: string, b: string) => [a, b].sort().join('|');

// ----------------------------------------------------------------------------
// Invariant checkers
// ----------------------------------------------------------------------------
export function stintViolations(f: RotationStintsFile): string[] {
  const v: string[] = [];
  const roster = new Set(f.players.map((p) => p.player_id));
  const games = new Map(f.games.map((g) => [g.game_id, g]));
  const minutesByGame = new Map<string, number>();
  const pointsByGame = new Map<string, [number, number]>();
  const ids = new Set<string>();
  for (const s of f.stints) {
    const g = games.get(s.game_id);
    if (!g) { v.push(`${s.stint_id}: game ${s.game_id} not in games[]`); continue; }
    if (ids.has(s.stint_id)) v.push(`${s.stint_id}: duplicate stint_id`);
    ids.add(s.stint_id);
    if (s.game_date !== g.game_date || s.opponent !== g.opponent) v.push(`${s.stint_id}: date/opponent differ from games[]`);
    if (s.period > g.periods) v.push(`${s.stint_id}: period ${s.period} > game periods ${g.periods}`);
    // Clock: inside its period, and minutes = (end - start) / 60.
    const pStart = s.period <= 4 ? (s.period - 1) * 720 : 2880 + (s.period - 5) * 300;
    const pEnd = s.period <= 4 ? pStart + 720 : pStart + 300;
    if (!(s.start_clock >= pStart && s.end_clock <= pEnd && s.end_clock > s.start_clock))
      v.push(`${s.stint_id}: clock ${s.start_clock}-${s.end_clock} outside period ${s.period}`);
    if (Math.abs(s.minutes - (s.end_clock - s.start_clock) / 60) > 0.001) v.push(`${s.stint_id}: minutes != clock span`);
    // Five distinct rostered players, counts in lineup order.
    if (new Set(s.lineup).size !== 5) v.push(`${s.stint_id}: lineup not 5 distinct players`);
    s.lineup.forEach((id, i) => {
      if (!roster.has(id)) v.push(`${s.stint_id}: ${id} not in players[]`);
      if (s.player_counts[i]?.player_id !== id) v.push(`${s.stint_id}: player_counts[${i}] is not lineup[${i}]`);
    });
    // Makes <= attempts; points and margin add up from this team's side.
    let pts = 0, fgm = 0, misses = 0, ast = 0, oreb = 0, dreb = 0;
    for (const c of s.player_counts) {
      if (c.fgm_rim > c.fga_rim || c.fgm_mid > c.fga_mid || c.fgm_three > c.fga_three || c.ftm > c.fta)
        v.push(`${s.stint_id}: ${c.player_id} makes exceed attempts`);
      pts += 2 * (c.fgm_rim + c.fgm_mid) + 3 * c.fgm_three + c.ftm;
      fgm += c.fgm_rim + c.fgm_mid + c.fgm_three;
      misses += c.fga_rim - c.fgm_rim + c.fga_mid - c.fgm_mid + c.fga_three - c.fgm_three;
      ast += c.ast; oreb += c.oreb; dreb += c.dreb;
    }
    const o = s.opponent_shooting;
    if (o.fgm > o.fga || o.fg3m > o.fg3a || o.fg3a > o.fga || o.fg3m > o.fgm || o.ftm > o.fta)
      v.push(`${s.stint_id}: opponent makes exceed attempts`);
    const oppPts = 2 * (o.fgm - o.fg3m) + 3 * o.fg3m + o.ftm;
    if (pts !== s.team_points) v.push(`${s.stint_id}: team_points ${s.team_points} != counted ${pts}`);
    if (oppPts !== s.opponent_points) v.push(`${s.stint_id}: opponent_points ${s.opponent_points} != counted ${oppPts}`);
    if (s.team_margin !== s.team_points - s.opponent_points) v.push(`${s.stint_id}: team_margin is not this team's side`);
    if (ast > fgm) v.push(`${s.stint_id}: assists exceed made shots`);
    if (oreb > s.oreb_chances || s.oreb_chances > misses) v.push(`${s.stint_id}: oreb/oreb_chances inconsistent`);
    if (dreb > s.dreb_chances || s.dreb_chances > o.fga - o.fgm) v.push(`${s.stint_id}: dreb/dreb_chances inconsistent`);
    minutesByGame.set(s.game_id, (minutesByGame.get(s.game_id) ?? 0) + s.minutes);
    const pg = pointsByGame.get(s.game_id) ?? [0, 0];
    pointsByGame.set(s.game_id, [pg[0] + s.team_points, pg[1] + s.opponent_points]);
  }
  // A team's stint minutes per game = 48 + 5 x OT; stint points = final score.
  for (const g of f.games) {
    const want = gameMinutes(g.periods);
    const got = minutesByGame.get(g.game_id) ?? 0;
    if (Math.abs(got - want) > MINUTE_TOL) v.push(`game ${g.game_id}: stint minutes ${got.toFixed(3)} != ${want}`);
    const [tp, op] = pointsByGame.get(g.game_id) ?? [0, 0];
    if (tp !== g.team_points || op !== g.opponent_points) v.push(`game ${g.game_id}: stint points ${tp}-${op} != final ${g.team_points}-${g.opponent_points}`);
  }
  return v;
}

export function cardViolations(f: RotationCardsFile): string[] {
  const v: string[] = [];
  const floorOf = (stat: RotationStatKey) => f.floors[stat];
  for (const k of ROTATION_STAT_KEYS)
    if (f.floors[k] < ROTATION_FLOOR_MINUTES_MIN) v.push(`floor ${k}=${f.floors[k]} below ${ROTATION_FLOOR_MINUTES_MIN}`);
  if (f.cards.length > ROTATION_MAX_CARDS) v.push(`${f.cards.length} cards > ${ROTATION_MAX_CARDS}`);
  const perPair = new Map<string, number>();
  for (const c of f.cards) perPair.set(pairKey(c.player_a_id, c.player_b_id), (perPair.get(pairKey(c.player_a_id, c.player_b_id)) ?? 0) + 1);
  for (const [k, n] of perPair) if (n > ROTATION_MAX_CARDS_PER_PAIR) v.push(`pair ${k} has ${n} cards > ${ROTATION_MAX_CARDS_PER_PAIR}`);
  f.cards.forEach((c, i) => { if (c.rank !== i + 1) v.push(`cards[${i}] rank ${c.rank} != ${i + 1}`); });
  f.also_passed.forEach((c, i) => {
    if (c.rank !== f.cards.length + i + 1) v.push(`also_passed[${i}] rank ${c.rank} does not continue after cards`);
    const full = f.cards.length >= ROTATION_MAX_CARDS;
    const pairFull = (perPair.get(pairKey(c.player_a_id, c.player_b_id)) ?? 0) >= ROTATION_MAX_CARDS_PER_PAIR;
    if (!full && !pairFull) v.push(`also_passed[${i}] was not cut by either cap`);
  });
  const seen = new Set<string>();
  for (const [where, list] of [['cards', f.cards], ['also_passed', f.also_passed]] as const) {
    list.forEach((c, i) => {
      const tag = `${where}[${i}]`;
      if (ROTATION_STAT_CATEGORY[c.stat] !== 'impact') v.push(`${tag}: ${c.stat} is a Style stat; only Impact stats are carded`);
      // Both adjusted and raw must be present numbers (the schema also requires them).
      if (typeof c.adjusted !== 'number' || typeof c.raw !== 'number') v.push(`${tag}: adjusted and raw must both be present`);
      if (c.minutes < floorOf(c.stat)) v.push(`${tag}: minutes ${c.minutes} < ${c.stat} floor ${floorOf(c.stat)}`);
      if (!c.passed_fdr) v.push(`${tag}: passed_fdr is false`);
      if (!(c.interval_low <= c.adjusted && c.adjusted <= c.interval_high)) v.push(`${tag}: adjusted outside its interval`);
      if (c.interval_low <= 0 && c.interval_high >= 0) v.push(`${tag}: interval includes zero`);
      if (c.player_a_id === c.player_b_id) v.push(`${tag}: pair is one player`);
      const on = [...c.explorer.on].sort().join('|');
      if (on !== pairKey(c.player_a_id, c.player_b_id) || c.explorer.off.length !== 0 || c.explorer.season !== f.season)
        v.push(`${tag}: explorer link does not open this pair's split`);
      const key = `${pairKey(c.player_a_id, c.player_b_id)}#${c.stat}`;
      if (seen.has(key)) v.push(`${tag}: duplicate pair x stat`);
      seen.add(key);
    });
  }
  f.near_qualifying.forEach((n, i) => {
    const floor = floorOf(n.stat);
    if (ROTATION_STAT_CATEGORY[n.stat] !== 'impact') v.push(`near_qualifying[${i}]: ${n.stat} is a Style stat; only Impact stats are listed`);
    if (n.minutes >= floor) v.push(`near_qualifying[${i}]: minutes ${n.minutes} already meet the floor`);
    if (Math.abs(n.minutes + n.minutes_needed - floor) > MINUTE_TOL) v.push(`near_qualifying[${i}]: minutes_needed != floor - minutes`);
  });
  if (f.cards.length === 0 && !f.unavailable_reason) v.push('no cards but no unavailable_reason');
  if (f.cards.length > 0 && f.unavailable_reason !== null) v.push('unavailable_reason set while cards exist');
  return v;
}

export function mapViolations(f: RotationMapFile): string[] {
  const v: string[] = [];
  const ids = new Set(f.players.map((p) => p.player_id));
  for (const g of f.games) {
    const n = gameMinutes(g.periods);
    if (g.margin.length !== n) v.push(`game ${g.game_id}: margin has ${g.margin.length} minutes, want ${n}`);
    for (const p of g.players) {
      if (!ids.has(p.player_id)) v.push(`game ${g.game_id}: ${p.player_id} missing from season players[]`);
      if (p.on_court.length !== n) v.push(`game ${g.game_id}: ${p.player_id} on_court has ${p.on_court.length} minutes, want ${n}`);
    }
    for (let m = 0; m < n; m++) {
      const on = g.players.reduce((x, p) => x + (p.on_court[m] ?? 0), 0);
      if (Math.abs(on - 5) > SHARE_TOL) v.push(`game ${g.game_id} minute ${m + 1}: ${on.toFixed(3)} players on court`);
    }
  }
  // Season share = mean of per-game on_court for minutes 1..48; five on court per minute.
  for (let m = 0; m < REGULATION_MINUTES; m++) {
    const total = f.players.reduce((x, p) => x + p.share[m], 0);
    if (f.games.length && Math.abs(total - 5) > SHARE_TOL) v.push(`minute ${m + 1}: season shares sum to ${total.toFixed(3)}`);
  }
  const otGames = f.games.filter((g) => g.periods > 4);
  for (const p of f.players) {
    for (let m = 0; m < REGULATION_MINUTES; m++) {
      const per = f.games.map((g) => g.players.find((q) => q.player_id === p.player_id)?.on_court[m] ?? 0);
      const mean = per.reduce((a, b) => a + b, 0) / (per.length || 1);
      if (Math.abs(mean - p.share[m]) > SHARE_TOL) { v.push(`${p.player_id} minute ${m + 1}: share != mean of games`); break; }
    }
    if ((otGames.length === 0) !== (p.ot_share === null)) v.push(`${p.player_id}: ot_share null-ness does not match overtime games`);
  }
  return v;
}

export function indexViolations(f: RotationIndex): string[] {
  const v: string[] = [];
  if (new Set(f.teams.map((t) => t.team)).size !== f.teams.length) v.push('duplicate teams');
  // A subset of ROTATION_PILOT_TEAMS, not an exact match: an index written
  // before a team was added lists fewer active teams (rotation_file_checks.R).
  const stray = f.teams.filter((t) => t.pilot_active && !ROTATION_PILOT_TEAMS.includes(t.team)).map((t) => t.team);
  if (stray.length > 0) v.push(`pilot_active true for team(s) without live rotation pages: ${stray}`);
  if (f.seasons[0] !== f.current_season) v.push('seasons[0] is not current_season');
  return v;
}

/**
 * rotations/<team>_estimates.json (ranked-estimates spec, #294). Mirrors
 * .rfc_check_estimates() in rotation_file_checks.R.
 */
export function estimateViolations(f: RotationEstimatesFile): string[] {
  const v: string[] = [];
  if (JSON.stringify(f.minutes_options) !== JSON.stringify(ROTATION_ESTIMATE_MINUTES_OPTIONS))
    v.push(`minutes_options ${f.minutes_options.join(',')} != config`);
  if (f.minutes_default !== ROTATION_ESTIMATE_MINUTES_DEFAULT) v.push(`minutes_default ${f.minutes_default} != config`);
  if (!f.minutes_options.includes(f.minutes_default)) v.push('minutes_default is not an option');
  if (f.options.length !== f.minutes_options.length) v.push('options: one entry per minutes option');
  f.options.forEach((o, oi) => {
    const w = `options[${oi}]`;
    if (o.min_minutes !== f.minutes_options[oi]) v.push(`${w}: min_minutes ${o.min_minutes} != minutes_options[${oi}]`);
    const seen = new Set<string>();
    let imp = 0;
    let clear = 0;
    let strong = 0;
    o.estimates.forEach((e, k) => {
      const r = `${w}.estimates[${k}]`;
      const key = `${pairKey(e.player_a_id, e.player_b_id)} ${e.stat}`;
      if (seen.has(key)) v.push(`${r}: duplicate pair and stat`);
      seen.add(key);
      if (e.stat_category !== ROTATION_STAT_CATEGORY[e.stat]) v.push(`${r}: stat_category ${e.stat_category} != ${ROTATION_STAT_CATEGORY[e.stat]}`);
      if (e.minutes < o.min_minutes) v.push(`${r}: ${e.minutes} minutes under ${o.min_minutes}`);
      if (e.adjusted < e.interval_low || e.adjusted > e.interval_high) v.push(`${r}: adjusted outside its interval`);
      const c = e.interval_low > 0 || e.interval_high < 0;
      if (e.clear_of_zero !== c) v.push(`${r}: clear_of_zero disagrees with the interval`);
      if (e.strong && !e.clear_of_zero) v.push(`${r}: strong without clear_of_zero`);
      if (e.stat_category === 'impact') {
        imp += 1;
        if (e.p_adjusted === null || e.p_adjusted < e.p_value - 1e-12) v.push(`${r}: p_adjusted must be >= p_value for an Impact row`);
        else if (e.strong !== (c && e.p_adjusted <= f.fdr_q)) v.push(`${r}: strong disagrees with the card rule`);
      } else {
        if (e.p_adjusted !== null) v.push(`${r}: p_adjusted must be null for a Style row`);
        if (e.strong) v.push(`${r}: a Style row cannot be strong`);
      }
      if (e.clear_of_zero) clear += 1;
      if (e.strong) strong += 1;
    });
    if (o.clear_of_zero !== clear) v.push(`${w}: clear_of_zero count ${o.clear_of_zero} != ${clear} rows`);
    if (o.strong !== strong) v.push(`${w}: strong count ${o.strong} != ${strong} rows`);
    if (o.tests < imp || o.tests > imp + o.dropped) v.push(`${w}: tests ${o.tests} inconsistent with ${imp} Impact rows`);
  });
  return v;
}

/**
 * One team's estimates against its cards: every card and also-passed entry
 * appears, with the same minutes, in each option whose minutes it clears.
 */
export function estimatesVsCardsViolations(e: RotationEstimatesFile, c: RotationCardsFile): string[] {
  const v: string[] = [];
  const mins = new Map<string, number>();
  for (const o of e.options) for (const r of o.estimates) mins.set(pairKey(r.player_a_id, r.player_b_id), r.minutes);
  for (const card of [...c.cards, ...c.also_passed]) {
    const pk = pairKey(card.player_a_id, card.player_b_id);
    const m = mins.get(pk);
    if (m !== undefined && Math.abs(m - card.minutes) >= 0.011) v.push(`pair ${pk}: ${m} minutes, cards file ${card.minutes}`);
    for (const o of e.options) {
      if (card.minutes < o.min_minutes) continue;
      if (!o.estimates.some((r) => pairKey(r.player_a_id, r.player_b_id) === pk && r.stat === card.stat))
        v.push(`card ${pk} ${card.stat} missing from the ${o.min_minutes}-minute option`);
    }
  }
  return v;
}

/**
 * rotations/league_estimates.json (League summary grid, #294). Mirrors
 * .rfc_check_league_estimates() in rotation_file_checks.R.
 */
export function leagueEstimatesViolations(f: RotationLeagueEstimatesFile): string[] {
  const v: string[] = [];
  if (f.top_n !== ROTATION_LEAGUE_TOP_N) v.push(`top_n ${f.top_n} != ${ROTATION_LEAGUE_TOP_N}`);
  if (JSON.stringify(f.minutes_options) !== JSON.stringify(ROTATION_ESTIMATE_MINUTES_OPTIONS))
    v.push(`minutes_options ${f.minutes_options.join(',')} != config`);
  if (f.minutes_default !== ROTATION_ESTIMATE_MINUTES_DEFAULT)
    v.push(`minutes_default ${f.minutes_default} != config`);
  if (!f.minutes_options.includes(f.minutes_default)) v.push('minutes_default is not an option');
  if (f.options.length !== f.minutes_options.length) v.push('options: one entry per minutes option');

  const missingSet = new Set(f.missing_teams);
  if (missingSet.size !== f.missing_teams.length) v.push('missing_teams has duplicate team codes');
  if (JSON.stringify([...f.missing_teams].sort()) !== JSON.stringify(f.missing_teams)) {
    v.push('missing_teams must be sorted');
  }

  f.options.forEach((o, oi) => {
    const ow = `options[${oi}]`;
    if (o.min_minutes !== f.minutes_options[oi]) v.push(`${ow}: min_minutes ${o.min_minutes} != minutes_options[${oi}]`);
    const statKeys = Object.keys(o.stats);
    if (JSON.stringify(statKeys) !== JSON.stringify([...ROTATION_STAT_KEYS])) {
      v.push(`${ow}.stats: keys are not in contract stat order`);
    }
    for (const stat of ROTATION_STAT_KEYS) {
      const bucket = o.stats[stat];
      if (!bucket) continue;
      const bw = `${ow}.stats.${stat}`;
      if (bucket.rows.length > f.top_n) v.push(`${bw}: ${bucket.rows.length} rows > top_n (${f.top_n})`);
      if (bucket.total_clear < bucket.rows.length) {
        v.push(`${bw}: total_clear ${bucket.total_clear} < rows.length ${bucket.rows.length}`);
      }
      const wantLen = Math.min(f.top_n, bucket.total_clear);
      if (bucket.rows.length !== wantLen) {
        v.push(`${bw}: rows.length ${bucket.rows.length} != min(top_n, total_clear) ${wantLen}`);
      }
      const seen = new Set<string>();
      const cat = ROTATION_STAT_CATEGORY[stat];
      bucket.rows.forEach((r, k) => {
        const rw = `${bw}.rows[${k}]`;
        if (missingSet.has(r.team)) v.push(`${rw}: team ${r.team} is in missing_teams`);
        if (r.player_a_id === r.player_b_id) v.push(`${rw}: pair is one player`);
        if (r.stat !== stat) v.push(`${rw}: stat ${r.stat} != ${stat}`);
        if (r.stat_category !== cat) v.push(`${rw}: stat_category ${r.stat_category} != ${cat}`);
        if (r.minutes < o.min_minutes) v.push(`${rw}: ${r.minutes} minutes under ${o.min_minutes}`);
        if (r.adjusted < r.interval_low || r.adjusted > r.interval_high) v.push(`${rw}: adjusted outside its interval`);
        if (!r.clear_of_zero) v.push(`${rw}: clear_of_zero must be true`);
        if (!(r.interval_low > 0 || r.interval_high < 0)) v.push(`${rw}: interval does not exclude zero`);
        if (cat === 'impact') {
          if (r.p_adjusted === null || r.p_adjusted < r.p_value - 1e-12) {
            v.push(`${rw}: p_adjusted must be >= p_value for an Impact row`);
          }
        } else {
          if (r.p_adjusted !== null) v.push(`${rw}: p_adjusted must be null for a Style row`);
          if (r.strong) v.push(`${rw}: a Style row cannot be strong`);
        }
        const key = `${r.team}|${pairKey(r.player_a_id, r.player_b_id)}|${r.stat}`;
        if (seen.has(key)) v.push(`${rw}: duplicate team, pair and stat`);
        seen.add(key);

        if (k > 0) {
          const prev = bucket.rows[k - 1];
          const absDiff = Math.abs(prev.adjusted) - Math.abs(r.adjusted);
          const adjDiff = -prev.adjusted - -r.adjusted;
          const outOfOrder =
            absDiff < 0 ||
            (absDiff === 0 &&
              (adjDiff > 0 ||
                (adjDiff === 0 &&
                  (prev.team > r.team ||
                    (prev.team === r.team &&
                      (prev.player_a_id > r.player_a_id ||
                        (prev.player_a_id === r.player_a_id && prev.player_b_id > r.player_b_id)))))));
          if (outOfOrder) v.push(`${bw}: rows[${k}] out of abs(adjusted) descending order`);
        }
      });
    }
  });
  return v;
}
