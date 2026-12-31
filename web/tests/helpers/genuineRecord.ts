import { regularSeasonById } from '@/lib/regularSeasonById';

/**
 * The ledger rows that model_diagnostics.json's genuine_pregame record is made of: graded
 * genuine forecasts of regular-season games. The ledger also keeps playoff games
 * (NFL_analytics#506), which the record leaves out. An id that cannot be classified is
 * kept, so the two counts disagree and the contract test fails instead of hiding it.
 */
export function genuineRecordRows<T extends { game_id: string; kind: string; home_won: boolean | null }>(rows: T[]): T[] {
  return rows.filter((r) => r.kind === 'genuine' && r.home_won !== null && regularSeasonById(r.game_id) !== false);
}
