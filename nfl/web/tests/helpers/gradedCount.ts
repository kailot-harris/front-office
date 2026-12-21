/**
 * Does the season's graded-game count add up with the games themselves?
 *
 * A tied game is completed but not graded (NFL_analytics#460), so the count may be short
 * of the completed games by exactly the ties, each named in `ties_left_out`. Any other
 * gap is a lost or invented game.
 */
interface CountedGame {
  game_id: string;
  is_completed?: boolean;
  home_score?: number | null;
  away_score?: number | null;
}

interface GradedCount {
  n_games_graded: number | number[];
  ties_left_out?: string[];
}

export function gradedCountProblems(games: CountedGame[], d: GradedCount, refreshState: boolean): string[] {
  const completed = games.filter((g) => g.is_completed);
  const latest = Array.isArray(d.n_games_graded) ? d.n_games_graded[d.n_games_graded.length - 1] : d.n_games_graded;

  if (d.ties_left_out === undefined) {
    // Written before the rule: only CI may see it, until the next full run. Ties were counted.
    if (!refreshState) return ['model_diagnostics.json has no ties_left_out list'];
    return completed.length === latest ? [] : [`${completed.length} completed games but ${latest} counted`];
  }

  const problems: string[] = [];
  const ties = completed.filter((g) => g.home_score != null && g.home_score === g.away_score).map((g) => g.game_id).sort();
  const named = [...d.ties_left_out].sort();
  if (JSON.stringify(ties) !== JSON.stringify(named)) {
    problems.push(`tied games are [${ties}] but ties_left_out names [${named}]`);
  }
  if (completed.length !== latest + named.length) {
    problems.push(`${completed.length} completed games but ${latest} graded + ${named.length} ties left out`);
  }
  return problems;
}
