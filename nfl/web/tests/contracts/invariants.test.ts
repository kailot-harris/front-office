/**
 * Layer 2 — statistical and structural invariants.
 *
 * Schema validation only proves each number is *in range*. These tests prove
 * the numbers are mutually *coherent*: mutually-exclusive outcomes summing to
 * one, complementary win probabilities, percentiles ordered, declared totals
 * reconciling with their parts.
 *
 * This is the layer that catches a plausible-looking but wrong export — the
 * failure mode that a schema check and a page render both sail straight past.
 */
import { describe, expect, it } from 'vitest';
import {
  LEAGUE,
  coachingDataset,
  diagnostics,
  groupBy,
  matchups,
  playoffs,
  qbs,
  salaryCap,
  standings,
  sumBy,
  teamEpa,
  clutch,
  dnaDataset,
  variantComparison,
} from '../helpers/datasets';
import { gradedCountProblems } from '../helpers/gradedCount';
import { refreshStateAllowed } from '../helpers/refreshState';
import { COACHING_FIGURE_KEYS, COACHING_REMOVED_FIELDS } from './schemas';

/** Tolerance for probabilities the export rounds to 3-4 decimals, per team. */
const roundingSlack = (n: number, dp = 3) => (n * 0.5) / 10 ** dp;

describe('standings — league structure', () => {
  const d = standings();

  it(`contains exactly ${LEAGUE.TEAM_COUNT} teams, one per franchise`, () => {
    expect(d.teams).toHaveLength(LEAGUE.TEAM_COUNT);
    expect(new Set(d.teams.map((t) => t.team)).size).toBe(LEAGUE.TEAM_COUNT);
  });

  it(`splits ${LEAGUE.TEAM_COUNT / 2} teams per conference`, () => {
    for (const conf of LEAGUE.CONFERENCES) {
      expect(d.teams.filter((t) => t.conference === conf)).toHaveLength(LEAGUE.TEAM_COUNT / 2);
    }
  });

  it(`has ${LEAGUE.DIVISION_COUNT} divisions of ${LEAGUE.TEAMS_PER_DIVISION}`, () => {
    const byDiv = groupBy(d.teams, (t) => t.division);
    expect(Object.keys(byDiv)).toHaveLength(LEAGUE.DIVISION_COUNT);
    for (const [div, teams] of Object.entries(byDiv)) {
      expect(teams, `${div} has ${teams.length} teams`).toHaveLength(LEAGUE.TEAMS_PER_DIVISION);
    }
  });

  it('division names agree with the conference field', () => {
    for (const t of d.teams) {
      expect(t.division.startsWith(t.conference), `${t.team}: ${t.division} vs ${t.conference}`).toBe(true);
    }
  });

  it('rank is a dense 1..32 permutation', () => {
    const ranks = d.teams.map((t) => t.rank).sort((a, b) => a - b);
    expect(ranks).toEqual(Array.from({ length: LEAGUE.TEAM_COUNT }, (_, i) => i + 1));
  });

  it('rank ordering is consistent with power_rating (rank 1 = strongest)', () => {
    const byRank = [...d.teams].sort((a, b) => a.rank - b.rank);
    for (let i = 1; i < byRank.length; i++) {
      expect(
        byRank[i - 1].power_rating,
        `rank ${byRank[i - 1].rank} (${byRank[i - 1].team}) is rated below rank ${byRank[i].rank} (${byRank[i].team})`,
      ).toBeGreaterThanOrEqual(byRank[i].power_rating);
    }
  });
});

describe('standings — per-team arithmetic', () => {
  const teams = standings().teams;

  it('point_diff === points_for - points_against', () => {
    for (const t of teams) {
      expect(t.point_diff, `${t.team}`).toBe(t.points_for - t.points_against);
    }
  });

  it('net_epa_roll === off_epa_roll - def_epa_roll', () => {
    for (const t of teams) {
      // Each component is rounded to 3dp independently upstream, so the
      // derived difference can legitimately be off by up to 0.001.
      expect(Math.abs(t.net_epa_roll - (t.off_epa_roll - t.def_epa_roll)), `${t.team}`)
        .toBeLessThanOrEqual(0.0011);
    }
  });

  it('wins_p10 <= wins_p25 <= wins_p75 <= wins_p90, projected_wins lies in [wins_p10, wins_p90], and the range fits inside the games still to play', () => {
    // wins_p10 / wins_p25 / wins_p75 / wins_p90 are the 10th / 25th / 75th / 90th percentiles
    // of each team's simulated final win total (run_playoff_odds_engine(), issue #251). Both
    // projected_wins and the season simulation draw from CACHE_PROJECTED_MATCHUPS's per-game
    // win probabilities, so projected_wins equals the simulation mean within Monte Carlo
    // error and lies within [wins_p10, wins_p90]. Every trial keeps the real completed
    // results and only simulates the remaining games, so the gap between p10 and p90 can
    // never exceed the number of games left.
    for (const t of teams) {
      expect(t.wins_p10, `${t.team} p10 above p25`).toBeLessThanOrEqual(t.wins_p25);
      expect(t.wins_p25, `${t.team} p25 above p75`).toBeLessThanOrEqual(t.wins_p75);
      expect(t.wins_p75, `${t.team} p75 above p90`).toBeLessThanOrEqual(t.wins_p90);
      if (t.projected_wins !== null) {
        expect(t.projected_wins, `${t.team} projected_wins below wins_p10`).toBeGreaterThanOrEqual(t.wins_p10);
        expect(t.projected_wins, `${t.team} projected_wins above wins_p90`).toBeLessThanOrEqual(t.wins_p90);
      } else {
        expect(t.projected_wins_unavailable_reason, `${t.team} null projected_wins without reason`).toBeTruthy();
      }
      expect(t.wins_p90 - t.wins_p10, `${t.team} range wider than the games left`)
        .toBeLessThanOrEqual(LEAGUE.SEASON_GAMES - t.games_played);
    }
  });

  it('games_played equals the schedule-derived completed-game count, per team', () => {
    // RULE: for every team, games_played === schedule_games_completed. Exactly. No slack.
    //
    // These are two independent derivations of the same quantity. games_played travels the
    // model's team-stats path (team_ratings_engine.R -> ratings_df -> export);
    // schedule_games_completed is counted straight off CACHE_SCHEDULES by the exporter
    // (CURRENT_SEASON, game_type == 'REG', both final scores non-NA). If the published payload
    // was assembled from caches that are out of step with each other - the classic case being
    // ratings carried over from an earlier run while the schedule moved on - the two disagree
    // and this test names the teams.
    //
    // Why not the old rule: this check used to be a league-wide spread heuristic (max - min <= 2,
    // with the trailing cohort capped at teams/4). That was a proxy, and a proxy with a shelf
    // life - the trailing cohort is every team whose bye has already passed, which grows all
    // season, so by roughly week 11 the bound would have tripped on perfectly correct data
    // (issue #44). A test that false-fails cannot gate the daily redeploy. The schedule is
    // ground truth; compare against it instead of guessing from the shape of the distribution.
    const mismatched = teams
      .filter((t) => t.games_played !== t.schedule_games_completed)
      .map((t) => `${t.team}: games_played=${t.games_played} vs schedule=${t.schedule_games_completed}`);
    expect(
      mismatched,
      'games_played disagrees with the schedule-derived completed-game count. One of the ' +
        'upstream caches is stale relative to the other - re-run the pipeline rather than ' +
        'relaxing this assertion. Offenders: ' + mismatched.join('; '),
    ).toEqual([]);

    // Sanity floor on the ground-truth field itself: a team cannot have played more than the
    // regular season is long, and all 32 franchises must be represented.
    expect(teams).toHaveLength(LEAGUE.TEAM_COUNT);
    for (const t of teams) {
      expect(t.schedule_games_completed, `${t.team} schedule count out of range`)
        .toBeGreaterThanOrEqual(0);
      expect(t.schedule_games_completed, `${t.team} schedule count out of range`)
        .toBeLessThanOrEqual(LEAGUE.SEASON_GAMES);
    }
  });

  it('deeper playoff rounds are never more likely than shallower ones', () => {
    for (const t of teams) {
      if (t.playoff_prob !== null) {
        expect(t.division_title_prob, `${t.team}: wins division more often than it makes the field`)
          .toBeLessThanOrEqual(t.playoff_prob + roundingSlack(1));
        expect(t.first_round_bye_prob, `${t.team}: gets a bye more often than it makes the field`)
          .toBeLessThanOrEqual(t.playoff_prob + roundingSlack(1));
        expect(t.conf_champ_prob, `${t.team}: wins conference more often than it makes the field`)
          .toBeLessThanOrEqual(t.playoff_prob + roundingSlack(1));
      } else {
        expect(t.playoff_prob_unavailable_reason, `${t.team} null playoff_prob without reason`).toBeTruthy();
      }
      expect(t.super_bowl_prob, `${t.team}: wins SB more often than it wins its conference`)
        .toBeLessThanOrEqual(t.conf_champ_prob + roundingSlack(1, 4));
    }
  });
});

describe('standings — mutually exclusive outcomes sum to one', () => {
  const teams = standings().teams;

  it('exactly 7 teams per conference make the playoffs', () => {
    for (const conf of LEAGUE.CONFERENCES) {
      const rows = teams.filter((t) => t.conference === conf);
      expect(sumBy(rows, (t) => t.playoff_prob ?? 0), `${conf} expected playoff teams`)
        .toBeCloseTo(LEAGUE.SEEDS_PER_CONFERENCE, 1);
    }
  });

  it('exactly one team wins each division', () => {
    const byDiv = groupBy(teams, (t) => t.division);
    const offenders: string[] = [];
    for (const [div, rows] of Object.entries(byDiv)) {
      const total = sumBy(rows, (t) => t.division_title_prob);
      if (Math.abs(total - 1) > LEAGUE.TEAMS_PER_DIVISION * roundingSlack(1) + 0.01) {
        offenders.push(`${div}: Σ division_title_prob = ${total.toFixed(3)}`);
      }
    }
    expect(
      offenders,
      'division_title_prob must sum to 1.000 within each division — exactly one team wins it.\n' +
        offenders.join('\n'),
    ).toEqual([]);
  });

  it('exactly one team per conference gets the first-round bye', () => {
    const offenders: string[] = [];
    for (const conf of LEAGUE.CONFERENCES) {
      const rows = teams.filter((t) => t.conference === conf);
      const total = sumBy(rows, (t) => t.first_round_bye_prob);
      if (Math.abs(total - LEAGUE.BYES_PER_CONFERENCE) > 16 * roundingSlack(1) + 0.01) {
        offenders.push(`${conf}: Σ first_round_bye_prob = ${total.toFixed(3)}`);
      }
    }
    expect(
      offenders,
      'in the 7-seed format only the #1 seed gets a bye, so this must sum to 1.000 per conference.\n' +
        offenders.join('\n'),
    ).toEqual([]);
  });

  it('exactly one team per conference wins the conference', () => {
    const offenders: string[] = [];
    for (const conf of LEAGUE.CONFERENCES) {
      const rows = teams.filter((t) => t.conference === conf);
      const total = sumBy(rows, (t) => t.conf_champ_prob);
      if (Math.abs(total - 1) > 16 * roundingSlack(1, 4) + 0.01) {
        offenders.push(`${conf}: Σ conf_champ_prob = ${total.toFixed(4)}`);
      }
    }
    expect(offenders, `conf_champ_prob must sum to 1.0000 per conference.\n${offenders.join('\n')}`).toEqual([]);
  });

  it('exactly one team wins the Super Bowl', () => {
    const total = sumBy(teams, (t) => t.super_bowl_prob);
    expect(total, 'Σ super_bowl_prob across all 32 teams must be 1.0000').toBeCloseTo(1, 2);
  });
});

describe('matchups — schedule integrity', () => {
  const d = matchups();

  it('active_week is one of available_weeks', () => {
    expect(d.available_weeks).toContain(d.active_week);
  });

  it('available_weeks is sorted, unique and gap-free', () => {
    expect(d.available_weeks).toEqual([...new Set(d.available_weeks)].sort((a, b) => a - b));
    for (let i = 1; i < d.available_weeks.length; i++) {
      expect(d.available_weeks[i] - d.available_weeks[i - 1], 'gap in available_weeks').toBe(1);
    }
  });

  it('every week referenced by a game is selectable in the UI', () => {
    const weeksWithGames = [...new Set(d.matchups.map((m) => m.week))].sort((a, b) => a - b);
    const unselectable = weeksWithGames.filter((w) => !d.available_weeks.includes(w));
    expect(unselectable, 'MatchupsClient only renders weeks in available_weeks').toEqual([]);
  });

  it('every selectable week actually has games (no empty slate)', () => {
    const weeksWithGames = new Set(d.matchups.map((m) => m.week));
    const empty = d.available_weeks.filter((w) => !weeksWithGames.has(w));
    expect(empty, 'these week buttons render an empty grid').toEqual([]);
  });

  it(`totals ${LEAGUE.GAMES_PER_SEASON} games across ${LEAGUE.REGULAR_SEASON_WEEKS} weeks`, () => {
    expect(d.matchups).toHaveLength(LEAGUE.GAMES_PER_SEASON);
    expect(d.available_weeks).toHaveLength(LEAGUE.REGULAR_SEASON_WEEKS);
  });

  it('game_id values are unique', () => {
    const ids = d.matchups.map((m) => m.game_id);
    const dupes = ids.filter((id, i) => ids.indexOf(id) !== i);
    expect([...new Set(dupes)]).toEqual([]);
  });

  it('game_id encodes the same season/week/teams as the row', () => {
    // nflverse game_id format: SEASON_WW_AWAY_HOME
    for (const m of d.matchups) {
      const expected = `${m.season}_${String(m.week).padStart(2, '0')}_${m.away_team}_${m.home_team}`;
      expect(m.game_id, 'game_id disagrees with its own row').toBe(expected);
    }
  });

  it('no team plays twice in the same week', () => {
    const offenders: string[] = [];
    for (const [week, games] of Object.entries(groupBy(d.matchups, (m) => String(m.week)))) {
      const appearances = new Map<string, number>();
      for (const g of games) {
        appearances.set(g.home_team, (appearances.get(g.home_team) ?? 0) + 1);
        appearances.set(g.away_team, (appearances.get(g.away_team) ?? 0) + 1);
      }
      for (const [team, n] of appearances) {
        if (n > 1) offenders.push(`week ${week}: ${team} appears ${n}x`);
      }
    }
    expect(offenders).toEqual([]);
  });

  it('no team plays itself', () => {
    expect(d.matchups.filter((m) => m.home_team === m.away_team).map((m) => m.game_id)).toEqual([]);
  });

  it(`each team plays exactly ${LEAGUE.SEASON_GAMES} games`, () => {
    const counts = new Map<string, number>();
    for (const m of d.matchups) {
      counts.set(m.home_team, (counts.get(m.home_team) ?? 0) + 1);
      counts.set(m.away_team, (counts.get(m.away_team) ?? 0) + 1);
    }
    const offenders = [...counts.entries()].filter(([, n]) => n !== LEAGUE.SEASON_GAMES);
    expect(offenders.map(([t, n]) => `${t}: ${n} games`)).toEqual([]);
  });

  it('gameday weekday string matches the actual calendar date', () => {
    const names = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
    const offenders = d.matchups
      .filter((m) => names[new Date(`${m.gameday}T12:00:00Z`).getUTCDay()] !== m.weekday)
      .map((m) => `${m.game_id}: ${m.gameday} is a ${names[new Date(`${m.gameday}T12:00:00Z`).getUTCDay()]}, labeled ${m.weekday}`);
    expect(offenders.slice(0, 10)).toEqual([]);
  });

  it('gameday ordering is consistent with week ordering', () => {
    const firstDayOf = new Map<number, string>();
    for (const m of d.matchups) {
      const prev = firstDayOf.get(m.week);
      if (!prev || m.gameday < prev) firstDayOf.set(m.week, m.gameday);
    }
    const weeks = [...firstDayOf.keys()].sort((a, b) => a - b);
    for (let i = 1; i < weeks.length; i++) {
      expect(
        firstDayOf.get(weeks[i])! > firstDayOf.get(weeks[i - 1])!,
        `week ${weeks[i]} starts on or before week ${weeks[i - 1]}`,
      ).toBe(true);
    }
  });
});

describe('matchups — projection coherence', () => {
  const d = matchups();

  it('home_win_prob + away_win_prob === 1 for projected games', () => {
    for (const m of d.matchups.filter((m) => m.has_projection && m.home_win_prob != null && m.away_win_prob != null)) {
      expect(m.home_win_prob! + m.away_win_prob!, `${m.game_id}`).toBeCloseTo(1, 2);
    }
  });

  it('the favorite by margin is also the favorite by win probability for projected games', () => {
    const offenders = d.matchups
      .filter((m) => m.has_projection && m.projected_margin != null && m.home_win_prob != null)
      .filter((m) => Math.abs(m.projected_margin!) > 0.5)
      .filter((m) => (m.projected_margin! > 0) !== (m.home_win_prob! > 0.5))
      .map((m) => `${m.game_id}: margin ${m.projected_margin} but home_win_prob ${m.home_win_prob}`);
    expect(offenders).toEqual([]);
  });

  it('rest_diff === home_rest_days - away_rest_days', () => {
    for (const m of d.matchups) {
      if (m.home_rest_days !== null && m.away_rest_days !== null) {
        expect(m.rest_diff, `${m.game_id}`).toBe(m.home_rest_days - m.away_rest_days);
      } else {
        expect(m.rest_diff, `${m.game_id}`).toBeNull();
        expect(m.rest_travel_unavailable_reason, `${m.game_id} null rest without reason`).toBeTruthy();
      }
    }
  });

  it('travel miles measure distance since the previous game, so week 1 has no prior-game travel (null or 0)', () => {
    // Confirmed semantics: a *home* team can carry travel miles (it flew back
    // from a road game), and nobody has a prior regular-season game before their
    // opener, so week 1 travel_miles is null (with reason) or 0.
    const wk1 = d.matchups.filter((m) => m.week === Math.min(...d.available_weeks));
    const offenders = wk1
      .filter((m) => (m.home_travel_miles !== null && m.home_travel_miles !== 0) || (m.away_travel_miles !== null && m.away_travel_miles !== 0))
      .map((m) => `${m.game_id}: ${m.away_travel_miles}/${m.home_travel_miles}`);
    expect(offenders).toEqual([]);
  });

  it('completed games carry a winner consistent with their scores', () => {
    const played = d.matchups.filter((m) => m.is_completed);
    // Before week 1 there is nothing to check; after a game day there must be.
    if (d.matchups.some((m) => m.gameday < d.generated_at.slice(0, 10))) {
      expect(played.length, 'no completed games to check').toBeGreaterThan(0);
    }
    for (const m of played) {
      const home = m.home_score!;
      const away = m.away_score!;
      // NB: actual_winner carries the full franchise name ("Seattle Seahawks"),
      // NOT the 2-3 letter code in home_team/away_team. Mixing those two ID
      // spaces in one row is the join hazard CLAUDE.md warns about, so the
      // test pins the format down rather than guessing at it.
      if (home === away) continue; // ties are covered by their own test below
      const expected = home > away ? m.home_team_name : m.away_team_name;
      expect(m.actual_winner, `${m.game_id} (${away}-${home})`).toBe(expected);
    }
  });

  it('prediction_correct agrees with the projected margin and the result', () => {
    // MatchupCard renders the projected margin and the correct/incorrect badge
    // in the same card, so these two fields must describe the same prediction.
    // They are reconstructed independently in tools/export_web_datasets.R:
    // `projected_margin` is derived back out of `home_win_prob` via
    // `qnorm(h_win_prob) * NFL_MARGIN_SIGMA`, where h_win_prob is chosen by a
    // `pred_winner == h_name` STRING comparison against the graded record.
    // When that comparison picks the wrong side, the card shows a favourite
    // that the badge then contradicts.
    const graded = d.matchups.filter((m) => m.is_completed && m.home_score !== m.away_score && m.has_projection && m.projected_margin != null);
    const offenders = graded
      .filter((m) => m.prediction_correct !== ((m.projected_margin! > 0) === (m.actual_winner === m.home_team_name)))
      .map(
        (m) =>
          `${m.game_id}: margin ${m.projected_margin! > 0 ? '+' : ''}${m.projected_margin} favors ` +
          `${m.projected_margin! > 0 ? m.home_team : m.away_team}, ${m.actual_winner} won ` +
          `${m.away_score}-${m.home_score}, badge says ${m.prediction_correct ? 'CORRECT' : 'WRONG'}`,
      );
    const flagAccuracy = graded.filter((m) => m.prediction_correct).length / graded.length;
    const marginAccuracy =
      graded.filter((m) => (m.projected_margin! > 0) === (m.actual_winner === m.home_team_name)).length / graded.length;
    expect(
      offenders.slice(0, 8),
      `${offenders.length}/${graded.length} completed games contradict themselves. ` +
        `The badges imply ${(flagAccuracy * 100).toFixed(1)}% accuracy; the displayed margins imply ` +
        `${(marginAccuracy * 100).toFixed(1)}%. Both cannot be right.`,
    ).toEqual([]);
  });

  it('a tied game is not credited to either team', () => {
    const ties = d.matchups.filter((m) => m.is_completed && m.home_score === m.away_score);
    const offenders = ties
      .filter((m) => m.actual_winner === m.home_team_name || m.actual_winner === m.away_team_name)
      .map((m) => `${m.game_id} finished ${m.away_score}-${m.away_score} but actual_winner="${m.actual_winner}"`);
    expect(
      offenders,
      'tools/export_web_datasets.R picks the winner with `if (h_score > a_score) h_name else a_name`, ' +
        'which silently awards every tie to the away team.',
    ).toEqual([]);
  });

  it('no game after the active week is marked completed', () => {
    const offenders = d.matchups
      .filter((m) => m.is_completed && m.week > d.active_week)
      .map((m) => `${m.game_id}: week ${m.week} completed, active week is ${d.active_week}`);
    expect(offenders).toEqual([]);
  });

  it('every week before the active week is fully graded', () => {
    // The active week itself may be mid-slate; earlier weeks must not be.
    const offenders: string[] = [];
    for (const [week, games] of Object.entries(groupBy(d.matchups, (m) => String(m.week)))) {
      if (Number(week) >= d.active_week) continue;
      const done = games.filter((g) => g.is_completed).length;
      if (done !== games.length) offenders.push(`week ${week}: ${done}/${games.length} graded`);
    }
    expect(offenders).toEqual([]);
  });

  it('graded games reconcile with the diagnostics game count', () => {
    // A tie is completed but not graded (NFL_analytics#460). The payload names each one, so
    // the only games allowed to be missing from the count are the ones that ended level.
    expect(gradedCountProblems(d.matchups, diagnostics(), refreshStateAllowed())).toEqual([]);
  });

  it('the graded-count check allows named ties and nothing else', () => {
    const game = (id: string, home: number | null, away: number | null) =>
      ({ game_id: id, is_completed: home !== null, home_score: home, away_score: away });
    const games = [game('win', 20, 10), game('tie', 13, 13), game('loss', 7, 9), game('later', null, null)];
    const check = (n: number[], ties?: string[], refreshed = false) =>
      gradedCountProblems(games, { n_games_graded: n, ties_left_out: ties }, refreshed).length;

    expect(check([1, 2], ['tie']), 'the tie is named and left out').toBe(0);
    expect(check([1, 1], ['tie']), 'a decided game went missing').toBeGreaterThan(0);
    expect(check([1, 3], ['tie']), 'the tie is named but still counted').toBeGreaterThan(0);
    expect(check([1, 2], []), 'the tie is missing without being named').toBeGreaterThan(0);
    expect(check([1, 1], ['tie', 'loss']), 'a decided game is named as a tie').toBeGreaterThan(0);
    expect(check([1, 3]), 'a payload without the list never passes the publish gate').toBeGreaterThan(0);
    expect(check([1, 3], undefined, true), 'a payload from before the rule, in the refresh state').toBe(0);
    expect(check([1, 2], undefined, true), 'even then the counts must agree').toBeGreaterThan(0);
  });
});

describe('playoffs — bracket structure', () => {
  const d = playoffs();

  it.each(['afc', 'nfc'] as const)('%s field is seeds 1..7, no duplicate teams', (conf) => {
    const seeds = conf === 'afc' ? d.afc_seeds : d.nfc_seeds;
    expect(seeds.map((s) => s.seed).sort((a, b) => a - b)).toEqual([1, 2, 3, 4, 5, 6, 7]);
    expect(new Set(seeds.map((s) => s.team)).size).toBe(LEAGUE.SEEDS_PER_CONFERENCE);
  });

  it.each(['afc', 'nfc'] as const)('%s seeds 1-4 are the four division winners', (conf) => {
    const seeds = conf === 'afc' ? d.afc_seeds : d.nfc_seeds;
    const top4 = seeds.filter((s) => s.seed <= 4);
    expect(new Set(top4.map((s) => s.division)).size, 'two division winners from one division').toBe(4);
  });

  it.each(['afc', 'nfc'] as const)('%s seeds 5-7 are wild cards', (conf) => {
    const seeds = conf === 'afc' ? d.afc_seeds : d.nfc_seeds;
    for (const s of seeds.filter((x) => x.seed >= 5)) {
      expect(s.role.toLowerCase(), `seed ${s.seed} ${s.team} role="${s.role}"`).toContain('wild');
    }
  });

  it('the two conferences share no teams', () => {
    const afc = new Set(d.afc_seeds.map((s) => s.team));
    const overlap = d.nfc_seeds.filter((s) => afc.has(s.team)).map((s) => s.team);
    expect(overlap).toEqual([]);
  });

  it('bubble teams are not already in the field', () => {
    const seeded = new Set([...d.afc_seeds, ...d.nfc_seeds].map((s) => s.team));
    const contradictions = [...d.afc_bubble, ...d.nfc_bubble].filter((b) => seeded.has(b.team)).map((b) => b.team);
    expect(contradictions).toEqual([]);
  });

  it('the #1 seed does not play a wild card round', () => {
    for (const seeds of [d.afc_seeds, d.nfc_seeds]) {
      const one = seeds.find((s) => s.seed === 1)!;
      expect(one.wild_card_win_prob, `${one.team} holds the bye yet has a wild-card win prob`).toBe(1);
    }
  });

  it('advancement probabilities are monotonically non-increasing by round', () => {
    for (const s of [...d.afc_seeds, ...d.nfc_seeds]) {
      expect(s.divisional_win_prob, `${s.team}`).toBeLessThanOrEqual(s.wild_card_win_prob + 1e-9);
      expect(s.conf_champ_win_prob, `${s.team}`).toBeLessThanOrEqual(s.divisional_win_prob + 1e-9);
      expect(s.super_bowl_win_prob, `${s.team}`).toBeLessThanOrEqual(s.conf_champ_win_prob + 1e-9);
    }
  });

  it.each(['afc', 'nfc'] as const)('exactly one %s team reaches the Super Bowl', (conf) => {
    const seeds = conf === 'afc' ? d.afc_seeds : d.nfc_seeds;
    expect(sumBy(seeds, (s) => s.conf_champ_win_prob), `Σ ${conf} conf_champ_win_prob`).toBeCloseTo(1, 2);
  });

  it.each(['afc', 'nfc'] as const)('exactly 4 %s teams win in the wild card round', (conf) => {
    // 3 wild card games + the #1 seed on bye = 4 teams in the divisional round.
    const seeds = conf === 'afc' ? d.afc_seeds : d.nfc_seeds;
    expect(sumBy(seeds, (s) => s.wild_card_win_prob)).toBeCloseTo(4, 1);
  });

  it.each(['afc', 'nfc'] as const)('exactly 2 %s teams win in the divisional round', (conf) => {
    const seeds = conf === 'afc' ? d.afc_seeds : d.nfc_seeds;
    expect(sumBy(seeds, (s) => s.divisional_win_prob)).toBeCloseTo(2, 1);
  });

  it('exactly one team wins the Super Bowl', () => {
    expect(sumBy([...d.afc_seeds, ...d.nfc_seeds], (s) => s.super_bowl_win_prob)).toBeCloseTo(1, 2);
  });

  it('seeding is consistent with win_pct within the division-winner and wild-card blocks', () => {
    for (const seeds of [d.afc_seeds, d.nfc_seeds]) {
      for (const block of [seeds.filter((s) => s.seed <= 4), seeds.filter((s) => s.seed >= 5)]) {
        const ordered = [...block].sort((a, b) => a.seed - b.seed);
        for (let i = 1; i < ordered.length; i++) {
          expect(
            ordered[i - 1].win_pct,
            `seed ${ordered[i - 1].seed} (${ordered[i - 1].team}) has a worse record than seed ${ordered[i].seed} (${ordered[i].team})`,
          ).toBeGreaterThanOrEqual(ordered[i].win_pct);
        }
      }
    }
  });
});

describe('playoffs — agreement with the standings dataset', () => {
  it('seeded teams carry the same power_rating in both datasets', () => {
    const byTeam = new Map(standings().teams.map((t) => [t.team, t]));
    for (const s of [...playoffs().afc_seeds, ...playoffs().nfc_seeds]) {
      const st = byTeam.get(s.team);
      expect(st, `${s.team} is seeded but missing from standings`).toBeDefined();
      expect(s.power_rating, `${s.team} power_rating`).toBeCloseTo(st!.power_rating, 1);
    }
  });

  // The seeds are today's standings; playoff_prob is the share of simulated seasons in which
  // a team finishes in the field (issue #251). A team seeded today can have a low simulated
  // probability and a bubble team a high one, so neither is asserted to out-rank the other.
  it('bubble teams are outside the field, carry the standings playoff_prob and are sorted by it', () => {
    const byTeam = new Map(standings().teams.map((t) => [t.team, t]));
    const d = playoffs();
    for (const conf of ['afc', 'nfc'] as const) {
      const seeded = new Set((conf === 'afc' ? d.afc_seeds : d.nfc_seeds).map((s) => s.team));
      const bubble = conf === 'afc' ? d.afc_bubble : d.nfc_bubble;
      for (const b of bubble) {
        expect(seeded.has(b.team), `${b.team} is both seeded and on the bubble`).toBe(false);
        expect(b.playoff_prob, `${b.team} bubble playoff_prob`).toBe(byTeam.get(b.team)?.playoff_prob);
      }
      for (let i = 1; i < bubble.length; i++) {
        expect(bubble[i - 1].playoff_prob, `${conf} bubble out of order at ${bubble[i].team}`)
          .toBeGreaterThanOrEqual(bubble[i].playoff_prob);
      }
    }
  });

  it('conference-title and Super Bowl probabilities come from the bracket simulation', () => {
    // Seeded teams publish the bracket simulation's own values; a team outside the current
    // field never enters the simulated bracket, so it publishes exactly 0 (issue #251).
    const d = playoffs();
    const seeds = new Map([...d.afc_seeds, ...d.nfc_seeds].map((s) => [s.team, s]));
    for (const t of standings().teams) {
      const s = seeds.get(t.team);
      if (s) {
        expect(t.conf_champ_prob, `${t.team} conf_champ_prob`).toBeCloseTo(s.conf_champ_win_prob, 4);
        expect(t.super_bowl_prob, `${t.team} super_bowl_prob`).toBeCloseTo(s.super_bowl_win_prob, 4);
      } else {
        expect(t.conf_champ_prob, `${t.team} is outside the field`).toBe(0);
        expect(t.super_bowl_prob, `${t.team} is outside the field`).toBe(0);
      }
    }
  });
});

describe('team EPA profiles', () => {
  const d = teamEpa();

  it(`covers all ${LEAGUE.TEAM_COUNT} teams exactly once`, () => {
    expect(d).toHaveLength(LEAGUE.TEAM_COUNT);
    expect(new Set(d.map((t) => t.team)).size).toBe(LEAGUE.TEAM_COUNT);
  });

  it('net_epa_per_play === off_epa_per_play - def_epa_per_play', () => {
    for (const t of d) {
      expect(Math.abs(t.net_epa_per_play - (t.off_epa_per_play - t.def_epa_per_play)), `${t.team}`)
        .toBeLessThanOrEqual(0.0011);
    }
  });

  it('league-average offensive and defensive EPA roughly cancel', () => {
    // Every offensive play is some defence's play, but each team's figures are
    // a trailing window of ITS last ROLLING_WINDOW_SIZE games. When bye weeks
    // differ, a game can sit in one team's window and not its opponent's, so
    // the two league means legitimately drift apart. On 2026-11-23, 8 of 68
    // windowed games were unmatched: -0.0063 vs -0.0145 published, while the
    // 60 matched games and the whole season both cancel exactly (-0.0125 and
    // -0.0098 on each side). So allow a bye-week gap (< 0.025) and still
    // catch real mis-aggregation (a swapped column or sign flip is ~0.1+).
    const off = sumBy(d, (t) => t.off_epa_per_play) / d.length;
    const def = sumBy(d, (t) => t.def_epa_per_play) / d.length;
    expect(
      Math.abs(off - def),
      `league mean off EPA ${off.toFixed(4)} vs def ${def.toFixed(4)}`,
    ).toBeLessThan(0.025);
  });

  it('league-average success rate sits in a believable band', () => {
    const off = sumBy(d, (t) => t.off_success_rate) / d.length;
    expect(off).toBeGreaterThan(40);
    expect(off).toBeLessThan(50);
  });

  it('division and conference agree with the standings dataset', () => {
    const byTeam = new Map(standings().teams.map((t) => [t.team, t]));
    for (const t of d) {
      expect(t.division, `${t.team} division`).toBe(byTeam.get(t.team)!.division);
      expect(t.conference, `${t.team} conference`).toBe(byTeam.get(t.team)!.conference);
      expect(t.team_name, `${t.team} name`).toBe(byTeam.get(t.team)!.team_name);
    }
  });

  it('games_in_sample is consistent across the league', () => {
    const vals = d.map((t) => t.games_in_sample);
    expect(Math.max(...vals) - Math.min(...vals), 'EPA sample windows differ by more than a bye week')
      .toBeLessThanOrEqual(1);
  });
});

describe('QB profiles', () => {
  const d = qbs();

  it('every franchise has exactly one listed starter', () => {
    const starters = groupBy(d.filter((q) => q.is_starter), (q) => q.team);
    const offenders = Object.entries(starters)
      .filter(([, rows]) => rows.length !== 1)
      .map(([team, rows]) => `${team}: ${rows.length} starters (${rows.map((r) => r.player_name).join(', ')})`);
    expect(offenders).toEqual([]);
    expect(Object.keys(starters), 'a franchise has no listed starter').toHaveLength(LEAGUE.TEAM_COUNT);
  });

  it('player names are unique (no duplicated depth-chart rows)', () => {
    const names = d.map((q) => q.player_name);
    expect([...new Set(names.filter((n, i) => names.indexOf(n) !== i))]).toEqual([]);
  });

  it('every QB belongs to a team that exists in the standings', () => {
    const known = new Set(standings().teams.map((t) => t.team));
    expect([...new Set(d.map((q) => q.team).filter((t) => !known.has(t)))]).toEqual([]);
  });

  it('the leaderboard filter (starter OR >=35 attempts) yields at least 3 names', () => {
    // PlayersClient slices topEpa/topCpoe to 3; fewer qualifiers renders a
    // short podium rather than crashing, but it signals a broken export.
    const qualified = d.filter((q) => q.is_starter || (q.attempts_2026 ?? 0) >= 35);
    expect(qualified.length).toBeGreaterThanOrEqual(3);
  });

  it('starters are not outnumbered on attempts by their own backups', () => {
    const offenders: string[] = [];
    for (const [team, rows] of Object.entries(groupBy(d, (q) => q.team))) {
      const starter = rows.find((q) => q.is_starter);
      if (!starter) continue;
      const busier = rows.filter((q) => !q.is_starter && (q.attempts_2026 ?? 0) > (starter.attempts_2026 ?? 0));
      for (const b of busier) {
        offenders.push(`${team}: ${b.player_name} (${b.attempts_2026} att) > starter ${starter.player_name} (${starter.attempts_2026} att)`);
      }
    }
    expect(offenders).toEqual([]);
  });

  it('QB EPA/CPOE enforces 35-attempt sample floor and labels stat_basis (#252 PR B)', () => {
    for (const q of d) {
      const att26 = q.attempts_2026 ?? 0;
      const attCareer = q.attempts_career ?? 0;
      if (att26 >= 35) {
        expect(q.stat_basis, `${q.player_name} att26=${att26}`).toBe('2026');
      } else if (attCareer >= 35) {
        expect(q.stat_basis, `${q.player_name} attCareer=${attCareer}`).toBe('2024-2026');
      } else {
        expect(q.stat_basis, `${q.player_name} below floor`).toBeNull();
        expect(q.off_epa_roll, `${q.player_name} below floor must have null off_epa_roll`).toBeNull();
        expect(q.off_cpoe_roll, `${q.player_name} below floor must have null off_cpoe_roll`).toBeNull();
        expect(q.epa_unavailable_reason).toMatch(/Fewer than 35 pass attempts/);
        expect(q.cpoe_unavailable_reason).toMatch(/Fewer than 35 pass attempts/);
      }
    }
  });

  it('headshot hosts are allow-listed in next.config.mjs', () => {
    const allowed = ['a.espncdn.com', 'static.www.nfl.com', 'static.nfl.com'];
    const hosts = [...new Set(d.map((q) => new URL(q.headshot_url).host))];
    expect(hosts.filter((h) => !allowed.includes(h)), 'next/image would reject these hosts').toEqual([]);
  });
});

describe('coaching profiles (measured, NFL_analytics#171)', () => {
  const ds = coachingDataset();
  const d = ds.teams;
  const rules = ds.min_sample_rules;

  /** Same formula as build_coaching_dataset.R's coaching_min_n(), incl. the 6-dp rounding. */
  const minN = (perGame: number | null, floor: number, games: number) =>
    perGame === null ? floor : Math.max(floor, Math.ceil(Math.round(perGame * games * 1e6) / 1e6));

  it('carries generated_at and season at the top level', () => {
    expect(Object.keys(ds)[0], 'generated_at must be the first key (publish gate Assertion F)').toBe('generated_at');
    expect(Number.isNaN(Date.parse(ds.generated_at))).toBe(false);
    expect(Number.isInteger(ds.season)).toBe(true);
  });

  it(`covers all ${LEAGUE.TEAM_COUNT} teams exactly once`, () => {
    expect(d).toHaveLength(LEAGUE.TEAM_COUNT);
    expect(new Set(d.map((c) => c.team)).size).toBe(LEAGUE.TEAM_COUNT);
  });

  it('no removed field (staff, scheme, grade, aggression index) is present', () => {
    const present = new Set<string>([...Object.keys(ds), ...d.flatMap((c) => Object.keys(c))]);
    expect(COACHING_REMOVED_FIELDS.filter((f) => present.has(f))).toEqual([]);
  });

  it('every non-null figure has n >= min_n', () => {
    const offenders: string[] = [];
    for (const c of d) {
      for (const k of COACHING_FIGURE_KEYS) {
        const f = c[k];
        if (f.value !== null && f.n < f.min_n) offenders.push(`${c.team} ${k}: n=${f.n} < min_n=${f.min_n}`);
      }
    }
    expect(offenders).toEqual([]);
  });

  it("min_n = max(floor, ceil(per_game * games_coached)) for that team's games_coached", () => {
    expect(rules.map((r) => r.metric)).toEqual([...COACHING_FIGURE_KEYS]);
    const offenders: string[] = [];
    for (const c of d) {
      for (const r of rules) {
        const want = minN(r.per_game, r.floor, c.games_coached);
        const got = c[r.metric as (typeof COACHING_FIGURE_KEYS)[number]].min_n;
        if (got !== want) offenders.push(`${c.team} ${r.metric}: min_n=${got}, formula gives ${want}`);
      }
    }
    expect(offenders).toEqual([]);
  });

  it('a null figure is a sample below its minimum, never a missing measurement above it', () => {
    const offenders: string[] = [];
    for (const c of d) {
      for (const k of COACHING_FIGURE_KEYS) {
        const f = c[k];
        if (f.value === null && f.n >= f.min_n) offenders.push(`${c.team} ${k}: null with n=${f.n} >= ${f.min_n}`);
      }
    }
    expect(offenders).toEqual([]);
  });

  it('the coaching window sits inside the season played so far', () => {
    for (const c of d) {
      expect(c.games_coached, `${c.team} games_coached`).toBeLessThanOrEqual(ds.through_week);
      if (c.since_week !== null) expect(c.since_week, `${c.team} since_week`).toBeLessThanOrEqual(ds.through_week);
      expect(c.latest_game_id.startsWith(`${ds.season}_`), `${c.team} latest game ${c.latest_game_id}`).toBe(true);
      expect(c.latest_game_id.includes(`_${c.team}`), `${c.team} latest game ${c.latest_game_id}`).toBe(true);
    }
  });

  it('career_record agrees with the W-L-T counts and the truncation flag with the first season', () => {
    for (const c of d) {
      const expected = c.career_ties > 0
        ? `${c.career_wins}-${c.career_losses}-${c.career_ties}`
        : `${c.career_wins}-${c.career_losses}`;
      expect(c.career_record, c.team).toBe(expected);
      expect(c.career_wins + c.career_losses + c.career_ties, c.team).toBe(c.career_games);
      expect(c.career_games, `${c.team} career covers this season`).toBeGreaterThanOrEqual(c.games_coached);
      expect(c.career_possibly_truncated, c.team).toBe(c.career_first_season === ds.history_start_season);
    }
  });

  it('super_bowl_wins totals are not inflated beyond history', () => {
    // 27 Super Bowls fall inside the 1999+ schedule window; active HCs cannot hold more.
    expect(sumBy(d, (c) => c.super_bowl_wins)).toBeLessThanOrEqual(27);
  });
});

describe('salary cap', () => {
  const d = salaryCap();

  it(`covers all ${LEAGUE.TEAM_COUNT} teams exactly once`, () => {
    expect(d.teams).toHaveLength(LEAGUE.TEAM_COUNT);
    expect(new Set(d.teams.map((t) => t.team)).size).toBe(LEAGUE.TEAM_COUNT);
  });

  it('cap_ceiling is expressed in $M, matching how the UI prints it', () => {
    // SalaryCapClient renders `${data.cap_ceiling}M` verbatim. A switch to
    // raw dollars would print "$301200000M".
    expect(d.cap_ceiling).toBeGreaterThan(150);
    expect(d.cap_ceiling).toBeLessThan(600);
  });

  it('positional_spending apy reconciles with total_active_apy', () => {
    for (const t of d.teams) {
      const total = sumBy(Object.values(t.positional_spending), (p) => p.apy);
      expect(total, `${t.team}`).toBeCloseTo(t.total_active_apy, 0);
    }
  });

  it('positional_spending pct sums to 100', () => {
    for (const t of d.teams) {
      const total = sumBy(Object.values(t.positional_spending), (p) => p.pct);
      expect(total, `${t.team}`).toBeCloseTo(100, 0);
    }
  });

  it('positional_spending count sums to total_active_contracts', () => {
    for (const t of d.teams) {
      const total = sumBy(Object.values(t.positional_spending), (p) => p.count);
      expect(total, `${t.team}`).toBe(t.total_active_contracts);
    }
  });

  it('top_paid_players are ordered by APY and are a subset of team spend', () => {
    for (const t of d.teams) {
      for (let i = 1; i < t.top_paid_players.length; i++) {
        expect(t.top_paid_players[i - 1].apy, `${t.team} top_paid_players out of order`)
          .toBeGreaterThanOrEqual(t.top_paid_players[i].apy);
      }
      for (const p of t.top_paid_players) {
        expect(p.apy, `${t.team} ${p.player} APY exceeds the whole team's APY`).toBeLessThanOrEqual(t.total_active_apy);
      }
    }
  });

  it('top_league_contracts is sorted by APY descending', () => {
    const c = d.top_league_contracts;
    for (let i = 1; i < c.length; i++) {
      expect(c[i - 1].apy, `${c[i - 1].player} / ${c[i].player}`).toBeGreaterThanOrEqual(c[i].apy);
    }
  });

  it('apy_cap_pct implies a believable cap for the signing year', () => {
    // apy_cap_pct is measured against the cap in `year_signed`, not the 2026
    // ceiling, so it cannot be checked against cap_ceiling directly. What it
    // CAN be checked against is whether the implied cap is a real NFL cap.
    const offenders = d.top_league_contracts
      .filter((c) => c.apy_cap_pct > 0)
      .map((c) => ({ c, impliedCap: (c.apy / c.apy_cap_pct) * 100 }))
      .filter(({ impliedCap }) => impliedCap < 150 || impliedCap > d.cap_ceiling + 5)
      .map(({ c, impliedCap }) => `${c.player} (${c.year_signed}): apy ${c.apy} at ${c.apy_cap_pct}% implies a $${impliedCap.toFixed(0)}M cap`);
    expect(offenders.slice(0, 8)).toEqual([]);
  });

  it('contract value is at least the guaranteed money', () => {
    const offenders = d.top_league_contracts
      .filter((c) => c.guaranteed > c.value)
      .map((c) => `${c.player}: guaranteed ${c.guaranteed} > value ${c.value}`);
    expect(offenders).toEqual([]);
  });

  it('contract value is roughly apy * years', () => {
    const offenders = d.top_league_contracts
      .filter((c) => Math.abs(c.value - c.apy * c.years) > Math.max(2, c.value * 0.05))
      .map((c) => `${c.player}: value ${c.value} vs apy ${c.apy} x ${c.years}y = ${(c.apy * c.years).toFixed(1)}`);
    expect(offenders).toEqual([]);
  });

  // Issue #48: these three fields were generated by an unseeded `runif()` draw in
  // export_web_datasets.R and published as fact. They were removed rather than
  // re-derived (nflreadr exposes no real per-team dead money). This pins the
  // removal so a future change cannot quietly reintroduce fabricated figures.
  it('does not republish the fabricated dead-money fields (issue #48)', () => {
    const banned = ['dead_money', 'estimated_cap_space', 'cap_health_rating'];
    const offenders = d.teams.flatMap((t) =>
      banned.filter((f) => f in (t as unknown as Record<string, unknown>)).map((f) => `${t.team}.${f}`),
    );
    expect(offenders).toEqual([]);
  });

  it('every top_league_contract belongs to a team in the cap dataset', () => {
    const known = new Set(d.teams.map((t) => t.team));
    expect([...new Set(d.top_league_contracts.map((c) => c.team).filter((t) => !known.has(t)))]).toEqual([]);
  });
});

describe('model diagnostics', () => {
  const d = diagnostics();
  const asArray = <T,>(v: T | T[]): T[] => (Array.isArray(v) ? v : [v]);
  // An unavailable metric is null; range checks apply to the published values.
  const published = (v: number | null | (number | null)[]): number[] =>
    asArray(v).filter((x): x is number => x !== null);

  it('ensemble weights sum to 1', () => {
    const w = d.ensemble_weights;
    expect(w.ridge_massey + w.elo_dynamic).toBeCloseTo(1, 6);
  });

  it('every trajectory series has the same length', () => {
    const lengths = {
      season: asArray(d.season as number | number[]).length,
      last_evaluated: (Array.isArray(d.last_evaluated) ? d.last_evaluated : [d.last_evaluated]).length,
      n_games_graded: asArray(d.n_games_graded).length,
      overall_accuracy: asArray(d.overall_accuracy).length,
      overall_brier: asArray(d.overall_brier).length,
      overall_logloss: asArray(d.overall_logloss).length,
      brier_improvement: asArray(d.brier_improvement).length,
    };
    expect(new Set(Object.values(lengths)).size, `ragged series: ${JSON.stringify(lengths)}`).toBe(1);
  });

  it('n_games_graded is non-decreasing over the trajectory', () => {
    const n = asArray(d.n_games_graded);
    for (let i = 1; i < n.length; i++) {
      expect(n[i], `graded count fell from ${n[i - 1]} to ${n[i]} at index ${i}`).toBeGreaterThanOrEqual(n[i - 1]);
    }
  });

  it('accuracy, brier and logloss stay in valid ranges', () => {
    // overall_accuracy is in PERCENTAGE POINTS (e.g. 66.7), while
    // overall_brier / overall_logloss are proportions. DiagnosticsClient
    // relies on exactly that split (`accuracy.toFixed(1)}%`, no *100), so the
    // mixed units are load-bearing rather than a bug.
    for (const a of published(d.overall_accuracy)) {
      expect(a, 'accuracy should be percentage points, not a proportion').toBeGreaterThan(1);
      expect(a).toBeLessThanOrEqual(100);
    }
    for (const b of published(d.overall_brier)) {
      expect(b).toBeGreaterThan(0);
      expect(b).toBeLessThanOrEqual(0.25);
    }
    for (const l of published(d.overall_logloss)) {
      expect(l).toBeGreaterThan(0);
      expect(l).toBeLessThan(1);
    }
  });

  it('brier_improvement === brier_baseline - overall_brier', () => {
    const brier = asArray(d.overall_brier);
    const improvement = asArray(d.brier_improvement);
    for (let i = 0; i < brier.length; i++) {
      const score = brier[i];
      const gain = improvement[i];
      if (score === null || gain === null) {
        expect([score, gain], `index ${i}: brier and brier_improvement must be unavailable together`).toEqual([null, null]);
        continue;
      }
      // brier_improvement is the RELATIVE gain over the baseline, expressed in
      // percentage points: (baseline - brier) / baseline * 100.
      const expected = ((d.brier_baseline - score) / d.brier_baseline) * 100;
      expect(
        Math.abs(gain - expected) < 0.05,
        `index ${i}: brier_improvement=${gain} but (0.25-${score})/0.25*100 = ${expected.toFixed(2)}`,
      ).toBe(true);
    }
  });

  it('the model beats the 0.25 coin-flip Brier baseline', () => {
    for (const b of published(d.overall_brier)) expect(b).toBeLessThan(0.25);
  });

  it('calibration bins are ordered, non-overlapping and cover the counts', () => {
    const bins = d.calibration_curve;
    for (let i = 1; i < bins.length; i++) {
      expect(bins[i].predicted_mid, 'calibration bins out of order').toBeGreaterThan(bins[i - 1].predicted_mid);
    }
    expect(sumBy(bins, (b) => b.count), 'no graded predictions in the calibration curve').toBeGreaterThan(0);
  });

  it('calibration bin counts sum to the number of games actually graded', () => {
    // A calibration curve can only be built from games that have been played
    // and scored. If the bin counts total the full 272-game schedule while
    // n_games_graded says far fewer, the curve is not derived from the model's
    // own graded predictions.
    const graded = asArray(d.n_games_graded);
    const latest = graded[graded.length - 1];
    const binned = sumBy(d.calibration_curve, (b) => b.count);
    expect(
      binned,
      `calibration_curve bins total ${binned} games but only ${latest} have been graded — ` +
        'check tools/export_web_datasets.R, where calibration_curve is written as a literal list',
    ).toBe(latest);
  });

  it('brier_baseline is the value DiagnosticsClient recomputes against', () => {
    // DiagnosticsClient recomputes the per-row improvement with a hard-coded
    // 0.25 instead of reading data.brier_baseline. These agree today; this
    // test fails the moment the export changes the baseline and leaves that
    // call site behind.
    expect(d.brier_baseline, 'hard-coded 0.25 in DiagnosticsClient has drifted from the data').toBe(0.25);
  });

  it('calibration is broadly monotonic (higher predicted -> higher actual)', () => {
    // Compare the top and bottom thirds by weight rather than demanding strict
    // monotonicity, which small per-bin counts make noisy.
    const bins = d.calibration_curve.filter((b) => b.count > 0);
    const third = Math.max(1, Math.floor(bins.length / 3));
    const wmean = (rows: typeof bins) => sumBy(rows, (b) => (b.actual_win_rate ?? 0) * b.count) / sumBy(rows, (b) => b.count);
    const low = wmean(bins.slice(0, third));
    const high = wmean(bins.slice(-third));
    expect(high, `low-confidence bins hit ${low.toFixed(3)}, high-confidence bins ${high.toFixed(3)}`).toBeGreaterThan(low);
  });

  it('empty calibration bins publish actual_win_rate: null and populated bins are non-null (#252 PR B)', () => {
    for (const bin of d.calibration_curve) {
      if (bin.count === 0) {
        expect(bin.actual_win_rate, `empty bin ${bin.bin} must have actual_win_rate: null`).toBeNull();
      } else {
        expect(bin.actual_win_rate, `populated bin ${bin.bin} must have non-null actual_win_rate`).not.toBeNull();
      }
    }
    if (d.calibration_curve.length === 0) {
      expect(d.calibration_unavailable_reason).toBeTruthy();
    }
  });

  it('margin_sigma and home_field_adv are in NFL-plausible ranges', () => {
    expect(d.margin_sigma).toBeGreaterThan(10);
    expect(d.margin_sigma).toBeLessThan(18);
    expect(d.home_field_adv).toBeGreaterThan(0);
    expect(d.home_field_adv).toBeLessThan(4);
  });
});

describe('clutch — leverage and EPA delta invariants', () => {
  const profiles = clutch();

  it('contains at least 25 QBs', () => {
    expect(profiles.length).toBeGreaterThanOrEqual(25);
  });

  it('preserves mathematical invariant: clutchEpaDelta = clutchEpa - baselineEpa for qualified samples', () => {
    const qualified = profiles.filter(
      (p) => p.clutchEpa !== null && p.baselineEpa !== null && p.clutchEpaDelta !== null
    );
    // Nobody reaches the attempt floor in the first weeks of a season.
    if (profiles.some((p) => p.clutchAttempts >= p.minClutchAttempts)) {
      expect(qualified.length).toBeGreaterThan(0);
    }

    for (const p of qualified) {
      const expectedDelta = (p.clutchEpa as number) - (p.baselineEpa as number);
      expect(
        Math.abs((p.clutchEpaDelta as number) - expectedDelta),
        `clutchEpaDelta mismatch for ${p.playerName}: delta=${p.clutchEpaDelta}, expected=${expectedDelta}`
      ).toBeLessThanOrEqual(0.001);
    }
  });

  it('low-sample QBs have typed null for rate and efficiency metrics with INSUFFICIENT_SAMPLE provenance', () => {
    const lowSample = profiles.filter((p) => p.provenance === 'INSUFFICIENT_SAMPLE');
    for (const p of lowSample) {
      expect(p.clutchEpa).toBeNull();
      expect(p.baselineEpa).toBeNull();
      expect(p.clutchEpaDelta).toBeNull();
      expect(p.clutchSuccessRate).toBeNull();
      expect(p.clutchCpoe).toBeNull();
      expect(p.turnoverFragility).toBeNull();
      expect(p.fourthDownConversionRate ?? p.fourthDownAggressiveness ?? null).toBeNull();
    }
  });

  // NFL#80: a 7-attempt sample topped the board under the old 5-attempt minimum.
  // The builder's MIN_CLUTCH_PASS_ATTEMPTS is the owner's to tune, but never back below this floor.
  const CLUTCH_MIN_ATTEMPTS_FLOOR = 20;

  it(`exports one sample minimum of at least ${CLUTCH_MIN_ATTEMPTS_FLOOR} clutch pass attempts`, () => {
    const mins = new Set(profiles.map((p) => p.minClutchAttempts));
    expect(mins.size, `minClutchAttempts values: ${[...mins].join(', ')}`).toBe(1);
    const min = profiles[0].minClutchAttempts;
    expect(Number.isInteger(min), `minClutchAttempts is ${min}`).toBe(true);
    expect(min).toBeGreaterThanOrEqual(CLUTCH_MIN_ATTEMPTS_FLOOR);
  });

  it(`no QB below ${CLUTCH_MIN_ATTEMPTS_FLOOR} clutch pass attempts is qualified, rated or given an archetype`, () => {
    const violations = profiles.filter(
      (p) =>
        p.clutchAttempts < Math.max(CLUTCH_MIN_ATTEMPTS_FLOOR, p.minClutchAttempts ?? 0) &&
        (p.provenance !== 'INSUFFICIENT_SAMPLE' ||
          p.clutchArchetype !== 'Insufficient Sample' ||
          p.clutchEpaDelta !== null)
    );
    expect(
      violations.map((p) => `${p.playerName} (${p.clutchAttempts} att, ${p.clutchArchetype})`)
    ).toEqual([]);
  });

  it('qualification matches the exported minimum exactly', () => {
    for (const p of profiles) {
      const qualified = p.clutchAttempts >= p.minClutchAttempts;
      expect(
        p.provenance,
        `${p.playerName}: ${p.clutchAttempts} att vs minimum ${p.minClutchAttempts}`
      ).toBe(qualified ? 'REAL_CURRENT_SEASON' : 'INSUFFICIENT_SAMPLE');
    }
  });

  // clutchAttempts counts pass_attempt == 1 rows (passes, sacks, spikes); clutchPlays counts
  // pass == 1 | qb_dropback == 1 rows (passes, sacks, and scrambles; no spikes; NFL#168).
  // Because scrambles have pass_attempt == 0, dropbacks can exceed pass attempts whenever
  // scrambles outnumber spikes.
  it('clutch and baseline play/attempt counts are non-negative integers', () => {
    for (const p of profiles) {
      for (const field of ['clutchAttempts', 'clutchPlays', 'baselineAttempts', 'baselinePlays'] as const) {
        expect(Number.isInteger(p[field]) && p[field] >= 0, `${p.playerName} ${field}=${p[field]}`).toBe(true);
      }
    }
  });

  it('clutch counts are a subset of baseline counts', () => {
    for (const p of profiles) {
      expect(p.clutchAttempts, `${p.playerName} attempts`).toBeLessThanOrEqual(p.baselineAttempts);
      expect(p.clutchPlays, `${p.playerName} dropbacks`).toBeLessThanOrEqual(p.baselinePlays);
    }
  });

  it('covers a single season and week window', () => {
    expect(new Set(profiles.map((p) => p.season)).size).toBe(1);
    expect(new Set(profiles.map((p) => p.throughWeek)).size).toBe(1);
  });
});



describe('play style - window, null and similar-player invariants', () => {
  const d = dnaDataset();
  const byId = new Map(d.profiles.map((p) => [p.playerId, p]));
  const presentDims = (p: (typeof d.profiles)[number]) => Object.values(p.skillVector).filter((v) => v !== null).length;
  // Mirrors config.R DNA_MIN_DIMS_OVERALL / DNA_MIN_SHARED_DIMS
  const MIN_DIMS_OVERALL = 3;
  const MIN_SHARED_DIMS = 4;

  it('publishes one season window with a build time', () => {
    expect(d.season).toBeGreaterThanOrEqual(2020);
    expect(d.throughWeek).toBeGreaterThanOrEqual(1);
    expect(Number.isNaN(Date.parse(d.generatedAt))).toBe(false);
  });

  it('player ids are unique', () => {
    expect(byId.size).toBe(d.profiles.length);
  });

  it('every peer comp is another player of the same position, in the same window', () => {
    for (const p of d.profiles) {
      const ids = p.peerComps.map((c) => c.playerId);
      expect(new Set(ids).size, `${p.playerName} repeats a peer`).toBe(ids.length);
      for (const c of p.peerComps) {
        expect(c.playerId, `${p.playerName} is compared with themself`).not.toBe(p.playerId);
        const peer = byId.get(c.playerId);
        expect(peer, `${c.compName} is not in the dataset`).toBeDefined();
        expect(peer?.position).toBe(p.position);
        expect(c.position).toBe(p.position);
        expect(c.era).toBe(String(d.season));
      }
    }
  });

  it('peer comps are sorted by similarity, best first', () => {
    for (const p of d.profiles) {
      const sims = p.peerComps.map((c) => c.similarityPct);
      expect([...sims].sort((a, b) => b - a)).toEqual(sims);
    }
  });

  it('missing dimensions publish null, never a filler value', () => {
    for (const p of d.profiles) {
      p.radarAxes.forEach((ax) => expect(ax.value).toBe(p.skillVector[ax.axis]));
      expect(p.categoryScores).toEqual(p.skillVector);
      if (presentDims(p) < MIN_DIMS_OVERALL) {
        expect(p.overallRating, `${p.playerName} rating needs >= ${MIN_DIMS_OVERALL} dims`).toBeNull();
        expect(p.archetype).toBeNull();
      } else {
        expect(p.overallRating).not.toBeNull();
      }
    }
  });

  it('players with too few measured dimensions have no peers and are nobody elses peer', () => {
    const noData = new Set(d.profiles.filter((p) => presentDims(p) < MIN_SHARED_DIMS).map((p) => p.playerId));
    for (const p of d.profiles) {
      if (noData.has(p.playerId)) expect(p.peerComps).toEqual([]);
      for (const c of p.peerComps) expect(noData.has(c.playerId), `${c.compName} leaked as a peer`).toBe(false);
    }
  });
});

describe('variant_comparison.json — Plan C invariants', () => {
  const vc = variantComparison();
  const d = diagnostics();

  it('grades all 18 candidates on identical 6,232 walk-forward games with production first', () => {
    expect(vc.populations).toHaveLength(1);
    const pop = vc.populations[0];
    expect(pop.games).toBe(6232);
    expect(pop.variants).toHaveLength(18);
    expect(pop.variants[0].id).toBe('prod_ridge_elo_2model');
    expect(pop.variants[0].provenance).toBe('production');

    for (const v of pop.variants) {
      expect(v.classification).not.toBeNull();
      expect(v.accuracyInterval).not.toBeNull();
      expect(v.classification!.games).toBe(pop.games);
      expect(v.classification!.breakdowns.team).toHaveLength(32);
      expect(v.classification!.breakdowns.period).toHaveLength(23);
      const acc = v.classification!.metrics.accuracy!;
      expect(v.accuracyInterval!.low).toBeLessThanOrEqual(acc);
      expect(acc).toBeLessThanOrEqual(v.accuracyInterval!.high);
    }
  });

  it('preserves model_diagnostics.json production_backtest n_games and calibration metrics', () => {
    expect(d.production_backtest).toBeTruthy();
    expect(d.production_backtest!.candidate).toBe('prod_ridge_elo_2model');
    expect(d.production_backtest!.n_games).toBe(vc.populations[0].games);
    expect(d.production_backtest!.brier).not.toBeNull();
    expect(d.production_backtest!.logloss).not.toBeNull();
  });
});
