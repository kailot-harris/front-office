/**
 * Shared player detail panel (front-office#285), against the real published payloads:
 * which section reads which file, sections left out when a player has no data for them,
 * the (player_name, team) join for player_qb_profiles.json, the team page link
 * (TeamLink, never nested inside a link or button), and PlayerName opening the panel in
 * place under a host or linking to /players/?player=<id> otherwise. There is no Defense
 * section and no projection section: NFL publishes neither for players.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import {
  PLAYER_PAYLOADS,
  buildPlayerDetail,
  clearPlayerPayloadCache,
  clutchIsEmpty,
  dnaIsEmpty,
  type PlayerPayloads,
} from '@/components/playerDetail/playerDetailData';
import { attachQbIds, qbIdIndex, qbKey } from '@/components/playerDetail/playerIds';
import { PlayerDetailPanel, PlayerPanelBody } from '@/components/playerDetail/PlayerPanel';
import { PlayerName, playerPanelHref } from '@/components/playerDetail/PlayerName';
import { PlayerDetailHost } from '@/components/playerDetail/PlayerDetailContext';

const read = (file: string) =>
  JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', file), 'utf8'));

const PAYLOADS: PlayerPayloads = {
  dna: read(PLAYER_PAYLOADS.dna),
  clutch: read(PLAYER_PAYLOADS.clutch),
  qbProfiles: read(PLAYER_PAYLOADS.qbProfiles),
  passing: read(PLAYER_PAYLOADS.passing),
  leaders: read(PLAYER_PAYLOADS.leaders),
  seasonLines: read(PLAYER_PAYLOADS.seasonLines),
  qbRosters: read(PLAYER_PAYLOADS.qbRosters),
};

const ALL = ['rating', 'season', 'dna', 'clutch', 'passing', 'leaders'];

// Ids come from the data, so the tests follow each publish.
const allIds = Array.from(
  new Set([
    ...PAYLOADS.dna!.profiles.map((p) => p.playerId),
    ...PAYLOADS.clutch!.map((p) => p.playerId),
  ]),
);
const FULL_ID = allIds.find((id) => {
  const d = buildPlayerDetail(id, PAYLOADS);
  return d && d.rating && d.season && d.dna && d.clutch && d.passing && d.leaders;
})!;
// A non-QB: play style (and usually season totals) but no clutch, passing or QB rating.
const NON_QB_ID = PAYLOADS.dna!.profiles.find((p) => {
  const d = buildPlayerDetail(p.playerId, PAYLOADS);
  return d && d.dna && !d.clutch && !d.passing && p.position !== 'QB';
})!.playerId;

const sectionIds = () =>
  screen.queryAllByTestId(/^player-section-/).map((el) => el.getAttribute('data-testid')!.replace('player-section-', ''));

/** Fetch stub: /data/<file> from public/data. */
function stubFetch() {
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string) => {
      const file = String(url).split('/data/')[1];
      const p = path.join(process.cwd(), 'public', 'data', file ?? '');
      if (!file || !fs.existsSync(p)) return { ok: false, json: async () => null };
      return { ok: true, json: async () => JSON.parse(fs.readFileSync(p, 'utf8')) };
    }),
  );
}

beforeEach(() => {
  clearPlayerPayloadCache();
  stubFetch();
});
afterEach(() => {
  vi.unstubAllGlobals();
});

describe('player ids', () => {
  it('finds a full-data player and a non-QB in the published files', () => {
    expect(FULL_ID).toMatch(/^00-\d{7}$/);
    expect(NON_QB_ID).toMatch(/^00-\d{7}$/);
  });

  it('joins player_qb_profiles.json to the clutch GSIS id on (name, team)', () => {
    const withIds = attachQbIds(PAYLOADS.qbProfiles!, PAYLOADS.clutch!);
    const matched = withIds.filter((q) => q.player_id);
    expect(matched.length).toBeGreaterThan(withIds.length / 2);
    for (const q of matched) {
      const c = PAYLOADS.clutch!.find((r) => r.playerId === q.player_id)!;
      expect(qbKey(c.playerName, c.team)).toBe(qbKey(q.player_name, q.team));
    }
  });

  it('drops a (name, team) key two different ids share instead of guessing', () => {
    const rows = [
      { playerId: '00-0000001', playerName: 'Same Name', team: 'KC' },
      { playerId: '00-0000002', playerName: 'Same Name', team: 'KC' },
      { playerId: '00-0000003', playerName: 'Other', team: 'KC' },
    ];
    const index = qbIdIndex(rows);
    expect(index.has(qbKey('Same Name', 'KC'))).toBe(false);
    expect(index.get(qbKey('other', 'kc'))).toBe('00-0000003');
  });
});

describe('buildPlayerDetail', () => {
  it('reads every section from its payload for a player who has them all', () => {
    const d = buildPlayerDetail(FULL_ID, PAYLOADS)!;
    expect(d.id).toBe(FULL_ID);
    expect(d.dna!.profile.playerId).toBe(FULL_ID);
    expect(d.clutch!.playerId).toBe(FULL_ID);
    expect(d.passing!.player_id).toBe(FULL_ID);
    expect(d.leaders!.length).toBeGreaterThan(0);
    expect(d.rating!.qb).not.toBeNull();
    expect(qbKey(d.rating!.qb!.player_name, d.rating!.qb!.team)).toBe(qbKey(d.clutch!.playerName, d.clutch!.team));
  });

  it('returns null for an id no payload knows', () => {
    expect(buildPlayerDetail('00-9999999', PAYLOADS)).toBeNull();
  });

  it('leaves out play style, Clutch and Passing when the player has no row in those files', () => {
    const id = FULL_ID;
    const without: PlayerPayloads = {
      ...PAYLOADS,
      dna: { ...PAYLOADS.dna!, profiles: PAYLOADS.dna!.profiles.filter((p) => p.playerId !== id) },
      clutch: PAYLOADS.clutch!.filter((p) => p.playerId !== id),
      passing: PAYLOADS.passing!.filter((p) => p.player_id !== id),
    };
    const d = buildPlayerDetail(id, without)!;
    expect(d).not.toBeNull();
    expect(d.dna).toBeNull();
    expect(d.clutch).toBeNull();
    expect(d.passing).toBeNull();
    // Without the clutch row the QB profile cannot be joined, so only season totals and leaders remain.
    expect(d.rating).toBeNull();
    expect(d.season).not.toBeNull();
  });

  it('leaves out passing for a QB with no passes', () => {
    const row = PAYLOADS.passing!.find((p) => p.player_id === FULL_ID)!;
    const d = buildPlayerDetail(FULL_ID, {
      ...PAYLOADS,
      passing: PAYLOADS.passing!.map((p) => (p === row ? { ...p, total_passes: 0 } : p)),
    })!;
    expect(d.passing).toBeNull();
  });

  it('names the player from another payload when play style is missing', () => {
    const d = buildPlayerDetail(FULL_ID, { ...PAYLOADS, dna: null })!;
    expect(d.dna).toBeNull();
    expect(d.name).toBe(d.clutch!.playerName);
  });

  it('treats an all-null profile as no data', () => {
    // A fixed qualified row: early in a season the file has none.
    const c = {
      ...PAYLOADS.clutch![0],
      provenance: 'REAL_CURRENT_SEASON',
      clutchAttempts: 40,
      clutchEpa: 0.2,
      baselineEpa: 0.1,
      clutchEpaDelta: 0.1,
    } as NonNullable<typeof PAYLOADS.clutch>[number];
    expect(clutchIsEmpty(c)).toBe(false);
    expect(
      clutchIsEmpty({
        ...c,
        provenance: 'INSUFFICIENT_SAMPLE',
        clutchAttempts: 0,
        clutchEpa: null,
        baselineEpa: null,
        clutchEpaDelta: null,
        clutchSuccessRate: null,
        clutchCpoe: null,
        turnoverFragility: null,
      } as typeof c),
    ).toBe(true);
    const dn = PAYLOADS.dna!.profiles.find((p) => !dnaIsEmpty(p))!;
    expect(
      dnaIsEmpty({
        ...dn,
        archetype: null,
        overallRating: null,
        peerComps: [],
        radarAxes: dn.radarAxes.map((a) => ({ ...a, value: null })),
        statsSummary: { ...dn.statsSummary, games: 0 },
      } as unknown as typeof dn),
    ).toBe(true);
  });
});

describe('PlayerPanelBody', () => {
  it('renders every section for a player with full data, and no Defense section', () => {
    render(<PlayerPanelBody detail={buildPlayerDetail(FULL_ID, PAYLOADS)!} />);
    expect(sectionIds()).toEqual(ALL);
    expect(screen.queryByTestId('player-section-defense')).toBeNull();
    expect(screen.getByTestId('player-panel')).toHaveAttribute('data-player-id', FULL_ID);
  });

  it('omits the sections a non-QB has no data for', () => {
    render(<PlayerPanelBody detail={buildPlayerDetail(NON_QB_ID, PAYLOADS)!} />);
    const ids = sectionIds();
    expect(ids).toContain('dna');
    expect(ids).not.toContain('clutch');
    expect(ids).not.toContain('passing');
  });

  it('omits play style, Clutch and Passing for a player missing from those files', () => {
    const d = buildPlayerDetail(FULL_ID, { ...PAYLOADS, dna: null, clutch: null, passing: null })!;
    render(<PlayerPanelBody detail={d} />);
    expect(sectionIds()).toEqual(['season', 'leaders']);
  });

  it('links to the team page with TeamLink, and nests no link or button in another', () => {
    const d = buildPlayerDetail(FULL_ID, PAYLOADS)!;
    const { container } = render(<PlayerPanelBody detail={d} onOpenPlayer={() => {}} />);
    const teamLink = within(screen.getByTestId('player-team-link')).getByRole('link');
    expect(teamLink).toHaveAttribute('data-team-link', d.team);
    expect(teamLink.getAttribute('href')).toMatch(new RegExp(`/teams/${d.team}/?$`));
    expect(container.querySelectorAll('a a, a button, button a, button button')).toHaveLength(0);
  });

  it('peer names open the panel for that peer', async () => {
    const onOpen = vi.fn();
    // Fixed peers: a published profile may have none.
    const peer = (playerId: string, compName: string) => ({
      playerId,
      compName,
      era: '2026',
      archetype: null,
      position: 'WR' as const,
      similarityPct: 90,
      keySharedTrait: 'fixed trait',
    });
    const dna = {
      ...PAYLOADS.dna!,
      profiles: PAYLOADS.dna!.profiles.map((p) =>
        p.playerId === FULL_ID ? { ...p, peerComps: [peer('peer-a', 'Peer A'), peer('peer-b', 'Peer B')] } : p,
      ),
    };
    const d = buildPlayerDetail(FULL_ID, { ...PAYLOADS, dna })!;
    render(<PlayerPanelBody detail={d} onOpenPlayer={onOpen} />);
    const peers = within(screen.getByTestId('player-peers')).getAllByRole('button');
    expect(peers).toHaveLength(2);
    await userEvent.click(peers[1]);
    expect(onOpen).toHaveBeenCalledWith('peer-b');
  });
});

describe('PlayerDetailPanel', () => {
  it('loads the published files and titles the dialog with the player name', async () => {
    const name = buildPlayerDetail(FULL_ID, PAYLOADS)!.name;
    render(<PlayerDetailPanel playerId={FULL_ID} onClose={() => {}} />);
    const dialog = await screen.findByRole('dialog');
    await waitFor(() => expect(within(dialog).getByTestId('player-panel')).toBeInTheDocument());
    expect(document.getElementById('fo-detail-panel-title')).toHaveTextContent(name);
  });

  it('shows an error for an id with no published data', async () => {
    render(<PlayerDetailPanel playerId="00-9999999" onClose={() => {}} />);
    expect(await screen.findByTestId('player-panel-error')).toHaveTextContent('No published data for player id 00-9999999.');
  });

  it('renders nothing when no player is open', () => {
    render(<PlayerDetailPanel playerId={null} onClose={() => {}} />);
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
  });
});

describe('PlayerName', () => {
  it('is a button that opens the panel under a host', async () => {
    const open = vi.fn();
    render(
      <PlayerDetailHost detail={{ target: null, open, close: () => {} }}>
        <PlayerName id="00-0033873" name="Patrick Mahomes" />
      </PlayerDetailHost>,
    );
    const btn = screen.getByRole('button', { name: 'Patrick Mahomes' });
    expect(btn).toHaveAttribute('data-player-open', '00-0033873');
    await userEvent.click(btn);
    expect(open).toHaveBeenCalledWith({ kind: 'player', id: '00-0033873' });
  });

  it('links to /players/?player=<id> without a host', () => {
    render(<PlayerName id="00-0033873" name="Patrick Mahomes" />);
    const link = screen.getByRole('link', { name: 'Patrick Mahomes' });
    expect(link.getAttribute('href')).toMatch(/\/players\/?\?player=00-0033873$/);
    expect(playerPanelHref('00-0033873')).toBe('/players/?player=00-0033873');
  });

  it('is plain text without an id', () => {
    render(<PlayerName id={null} name="Unmatched Player" />);
    expect(screen.queryByRole('link')).toBeNull();
    expect(screen.queryByRole('button')).toBeNull();
    expect(screen.getByText('Unmatched Player')).toBeInTheDocument();
  });
});
