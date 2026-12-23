import type {
  LeaderConferenceKey, LeaderPlayerGroupKey, LeaderPositionKey, LeaderRow, LeaderView, LeaderViewKey,
  PlayerLeadersPayload,
} from './playerLeadersTypes';
import { PL_VIEW_ROW_FIELDS } from './playerLeadersTypes';

type WithViews = { key?: string; views?: Partial<Record<LeaderViewKey, LeaderView>> | unknown[] | null };

export function leaderViewKey(conf: LeaderConferenceKey, group: LeaderPlayerGroupKey, pos: LeaderPositionKey): LeaderViewKey {
  return `${conf}.${group}.${pos}`;
}

/**
 * Rows of one view of a card (a season card or a window card), joined to the player
 * table and returned in the LeaderRow shape the card component already renders.
 * A missing view (hidden window card, schema-1 file) is zero rows.
 * `team_games_played` is not carried by view rows; it is filled with 0 because the
 * panel does not display it.
 */
export function viewRows(
  payload: Pick<PlayerLeadersPayload, 'players'>,
  card: WithViews,
  conf: LeaderConferenceKey,
  group: LeaderPlayerGroupKey,
  pos: LeaderPositionKey,
): LeaderRow[] {
  const table = payload.players;
  const views = card.views as Partial<Record<LeaderViewKey, LeaderView>> | undefined | null;
  const view = views && !Array.isArray(views) ? views[leaderViewKey(conf, group, pos)] : undefined;
  if (!table || !view) return [];
  const pf = (name: string) => table.fields.indexOf(name);
  const idx = ['player_id', 'player', 'team', 'position', 'position_group'].map(pf);
  // A player table without one of these fields cannot name the rows: no rows, never "undefined".
  if (idx.some((i) => i < 0)) return [];
  const [iId, iName, iTeam, iPos, iGroup] = idx;
  const out: LeaderRow[] = [];
  for (const r of view.rows) {
    const pr = table.rows[r[0]];
    if (!pr) continue;
    const row: LeaderRow = {
      rank: r[1],
      player_id: String(pr[iId]),
      player: String(pr[iName]),
      team: String(pr[iTeam]),
      position: (pr[iPos] as string | null) ?? null,
      position_group: (pr[iGroup] as LeaderRow['position_group']) ?? null,
      value: r[2],
      sample: r[3],
      required: r[4],
      team_games_played: 0,
    };
    if (card.key) (row as LeaderRow & { key?: string }).key = card.key;
    const extra = row as unknown as Record<string, number | null>;
    for (let i = 5; i < PL_VIEW_ROW_FIELDS.length; i++) extra[PL_VIEW_ROW_FIELDS[i]] = r[i] as number | null;
    out.push(row);
  }
  return out;
}
