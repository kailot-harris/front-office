/**
 * Helpers for the rows of every qualified player in player_leaders.json (NFL_analytics#476).
 */
import {
  LEADER_VIEW_ROW_FIELDS,
  type LeaderCard,
  type LeaderPlayerTable,
  type LeaderViewRow,
  type PlayerLeadersPayload,
} from '../../lib/playerLeadersTypes';

type Scored = Record<string, unknown>;
const PLAYER_FIELDS: LeaderPlayerTable['fields'] = ['player_id', 'player', 'team', 'position', 'position_group'];

/**
 * Cards whose first ten rows are not the top 10 they show, one line per place that differs.
 * Git can merge two versions of the file without a conflict and leave the top 10 of one
 * beside the rows of the other.
 */
export function topTenMismatches(payload: PlayerLeadersPayload): string[] {
  const table = payload.players?.rows ?? [];
  const problems: string[] = [];
  for (const c of payload.cards) {
    if (!c.views) continue;
    const rows = c.views['all.all.all'].rows.slice(0, 10);
    for (let i = 0; i < Math.max(rows.length, c.leaders.length); i++) {
      const row = rows[i] as LeaderViewRow | undefined;
      const fromRow = row && [...(table[row[0]] ?? []), ...row.slice(1)];
      const leader = c.leaders[i] as unknown as Scored | undefined;
      const fromTopTen = leader && [...PLAYER_FIELDS, ...LEADER_VIEW_ROW_FIELDS.slice(1)].map((f) => leader[f] ?? null);
      if (JSON.stringify(fromRow) !== JSON.stringify(fromTopTen)) {
        problems.push(`${c.key} #${i + 1}: top 10 ${JSON.stringify(fromTopTen)}, rows ${JSON.stringify(fromRow)}`);
      }
    }
  }
  return problems;
}

/**
 * The payload with rows made from its own top 10s, for tests that must not depend on
 * whether the published file has its rows yet.
 */
export function withTopTenRows(payload: PlayerLeadersPayload, keys: string[]): PlayerLeadersPayload {
  const rows: LeaderPlayerTable['rows'] = [];
  const indexOf = (r: Scored) => {
    const at = rows.findIndex((p) => p[0] === r.player_id);
    return at >= 0 ? at : rows.push(PLAYER_FIELDS.map((f) => r[f] ?? null) as LeaderPlayerTable['rows'][number]) - 1;
  };
  const cards = payload.cards.map((c): LeaderCard => {
    if (!keys.includes(c.key)) return c;
    const view = (c.leaders as unknown as Scored[]).map(
      (r) => [indexOf(r), ...LEADER_VIEW_ROW_FIELDS.slice(1).map((f) => r[f] ?? null)] as unknown as LeaderViewRow,
    );
    return { ...c, views: { 'all.all.all': { count: view.length, rows: view } } };
  });
  return { ...payload, cards, players: { fields: PLAYER_FIELDS, rows } };
}
