/**
 * /players puts the props of its client components into the page's HTML. The rows
 * of every qualified player (NFL_analytics#476) are for a later Compare page and
 * nothing on /players reads them, so the page leaves them out.
 */
import { isValidElement, type ReactNode } from 'react';
import { describe, expect, it, vi } from 'vitest';
import PlayersPage from '../../app/players/page';
import { LeagueLeadersPanel } from '../../components/LeagueLeadersPanel';
import type { PlayerLeadersPayload } from '../../lib/playerLeadersTypes';
import { loadRaw } from '../helpers/datasets';
import { withTopTenRows } from '../helpers/leaderRows';

// The published file, with rows whether or not it has its own yet.
const { FILE } = vi.hoisted(() => ({ FILE: {} as PlayerLeadersPayload }));
Object.assign(FILE, withTopTenRows(loadRaw('player_leaders.json') as PlayerLeadersPayload, ['pass_ypg', 'rush_ypg', 'rec_ypg']));
vi.mock('@/lib/data', async (original) => ({
  ...(await original<typeof import('../../lib/data')>()),
  getPlayerLeaders: () => FILE,
}));

function panelData(node: ReactNode): PlayerLeadersPayload | undefined {
  if (Array.isArray(node)) return node.map(panelData).find(Boolean);
  if (!isValidElement(node)) return undefined;
  const props = node.props as { children?: ReactNode; data?: PlayerLeadersPayload };
  return node.type === LeagueLeadersPanel ? props.data : panelData(props.children);
}

describe('/players page weight', () => {
  const sent = panelData(PlayersPage()) as PlayerLeadersPayload;

  it('sends the panel every card and top 10 in the file', () => {
    expect(sent.cards.map((c) => [c.key, c.leaders])).toEqual(FILE.cards.map((c) => [c.key, c.leaders]));
  });

  it('leaves out the player table and the rows behind it', () => {
    expect(FILE.players?.rows.length).toBeGreaterThan(0);
    expect(FILE.cards.filter((c) => c.views)).toHaveLength(3);
    expect(sent.players).toBeUndefined();
    expect(sent.cards.filter((c) => c.views)).toEqual([]);
  });
});
