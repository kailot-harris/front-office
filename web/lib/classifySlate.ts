export interface SlateGameInput {
  is_completed?: boolean;
  home_score?: number | null;
  away_score?: number | null;
  prediction_correct?: boolean | null;
}

export interface SlateClassification {
  games: number;
  excluded: number;
  matrix: {
    tp: number;
    fp: number;
    fn: number;
    tn: number;
  };
  metrics: {
    precision: number | null;
    recall: number | null;
    specificity: number | null;
    f1: number | null;
  };
}

function roundRate(numerator: number, denominator: number): number | null {
  if (denominator <= 0) return null;
  return Math.round((numerator / denominator) * 10000) / 10000;
}

/**
 * Computes confusion matrix and classification metrics for a slate of games
 * from `prediction_correct` and final scores so correct counts match the
 * page's slate accuracy. Ties and completed games lacking scores/grading
 * count in `excluded`; unplayed games (`is_completed === false`) are skipped.
 */
export function classifySlate(rows: SlateGameInput[]): SlateClassification {
  let games = 0;
  let excluded = 0;
  let tp = 0;
  let fp = 0;
  let fn = 0;
  let tn = 0;

  for (const row of rows) {
    if (row.is_completed === false) continue;

    if (
      row.home_score === null ||
      row.home_score === undefined ||
      row.away_score === null ||
      row.away_score === undefined ||
      !Number.isFinite(row.home_score) ||
      !Number.isFinite(row.away_score) ||
      row.home_score === row.away_score ||
      row.prediction_correct === null ||
      row.prediction_correct === undefined
    ) {
      excluded += 1;
      continue;
    }

    const homeWon = row.home_score > row.away_score;
    const predHome = row.prediction_correct ? homeWon : !homeWon;

    games += 1;
    if (predHome && homeWon) tp += 1;
    else if (predHome && !homeWon) fp += 1;
    else if (!predHome && homeWon) fn += 1;
    else tn += 1;
  }

  const f1Denom = 2 * tp + fp + fn;

  return {
    games,
    excluded,
    matrix: { tp, fp, fn, tn },
    metrics: {
      precision: roundRate(tp, tp + fp),
      recall: roundRate(tp, tp + fn),
      specificity: roundRate(tn, tn + fp),
      f1: f1Denom > 0 ? roundRate(2 * tp, f1Denom) : null,
    },
  };
}
