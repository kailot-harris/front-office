import { describe, expect, it } from 'vitest';
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import manifest from '../../lib/fo-shared.json';

/**
 * Drift check for the shared UI folder (front-office#274, spec decision 10).
 * web/components/fo-shared/ and this test are byte-identical copies of
 * front-office/fo-shared-ui/, written by front-office/scripts/sync-fo-shared-ui.mjs,
 * which also writes the hashes in lib/fo-shared.json. Editing a copy here fails this
 * test: change the source, then re-run the sync in all four sport repos.
 */
const WEB = path.resolve(__dirname, '../..');
const entries = Object.entries(manifest.files as Record<string, string>);

describe('Front Office shared UI (fo-shared)', () => {
  it('lists every file in components/fo-shared and nothing else', () => {
    const onDisk = readdirSync(path.join(WEB, 'components/fo-shared'))
      .map((f) => `components/fo-shared/${f}`)
      .sort();
    const listed = entries.map(([to]) => to).filter((to) => to.startsWith('components/fo-shared/')).sort();
    expect(listed).toEqual(onDisk);
    expect(onDisk.length).toBeGreaterThan(0);
  });
  for (const [to, sha256] of entries) {
    it(`${to} is an unedited copy of fo-shared-ui`, () => {
      const got = createHash('sha256').update(readFileSync(path.join(WEB, to))).digest('hex');
      expect(got).toBe(sha256);
    });
  }
});

/**
 * My Teams (front-office#312, MT-1). Behaviour checks that run in node: storage through a
 * fake Storage, and the components rendered to static markup (what the export ships).
 * The plain-JS twin is checked against the same format in front-office
 * tools/test_fo_my_teams.mjs.
 */
// Hydration (#313): React's server render HTML-escapes text inside <style>
// (" becomes &quot;, > becomes &gt;), so the client text no longer matches and
// React throws #418/#425 on static-export pages. Shared CSS must go in through
// dangerouslySetInnerHTML, which is never escaped.
describe('Front Office shared UI: style blocks', () => {
  it('no shared component renders CSS as <style> text children', () => {
    const dir = path.join(WEB, 'components/fo-shared');
    for (const f of readdirSync(dir).filter((n) => n.endsWith('.tsx'))) {
      const src = readFileSync(path.join(dir, f), 'utf8');
      expect(src, `${f} renders <style>{...}</style>`).not.toMatch(/<style>\s*\{/);
    }
  });
});

describe('Front Office shared UI: My Teams', () => {
  class FakeStorage {
    map = new Map<string, string>();
    failGet = false;
    failSet = false;
    getItem(k: string) {
      if (this.failGet) throw new Error('blocked');
      return this.map.get(k) ?? null;
    }
    setItem(k: string, v: string) {
      if (this.failSet) throw new Error('full');
      this.map.set(k, v);
    }
  }

  it('stores one versioned fo-teams value and reads it back', async () => {
    const mt = await import('../../components/fo-shared/myTeams');
    const s = new FakeStorage();
    expect(mt.writeMyTeams([{ sport: 'nba', team: 'BOS' }, { sport: 'nfl', team: 'KC' }], s)).toBe(true);
    expect(s.getItem('fo-teams')).toBe(
      '{"v":1,"teams":[{"sport":"nba","team":"BOS"},{"sport":"nfl","team":"KC"}]}',
    );
    expect(mt.readMyTeams(s)).toEqual([{ sport: 'nba', team: 'BOS' }, { sport: 'nfl', team: 'KC' }]);
  });

  it('tolerates missing, corrupt, other-version and blocked storage', async () => {
    const mt = await import('../../components/fo-shared/myTeams');
    for (const raw of [null, '', '{', '[]', '{"v":2,"teams":[{"sport":"nba","team":"BOS"}]}']) {
      expect(mt.parseMyTeams(raw)).toEqual([]);
    }
    expect(
      mt.parseMyTeams('{"v":1,"teams":[{"sport":"nhl","team":"X"},{"sport":"nba","team":"BOS"},{"sport":"nba","team":"BOS"}]}'),
    ).toEqual([{ sport: 'nba', team: 'BOS' }]);
    const s = new FakeStorage();
    s.failGet = true;
    s.failSet = true;
    expect(() => mt.readMyTeams(s)).not.toThrow();
    expect(mt.writeMyTeams([{ sport: 'mlb', team: 'NYY' }], s)).toBe(false);
    expect(mt.readMyTeams(s)).toEqual([{ sport: 'mlb', team: 'NYY' }]);
  });

  it('follows, unfollows and reorders without duplicates', async () => {
    const mt = await import('../../components/fo-shared/myTeams');
    let list = mt.withTeam([], 'nba', 'BOS');
    list = mt.withTeam(list, 'wnba', 'LV');
    list = mt.withTeam(list, 'nba', 'BOS');
    expect(list).toHaveLength(2);
    expect(mt.moveTeam(list, 1, 0)).toEqual([{ sport: 'wnba', team: 'LV' }, { sport: 'nba', team: 'BOS' }]);
    expect(mt.withoutTeam(list, 'nba', 'BOS')).toEqual([{ sport: 'wnba', team: 'LV' }]);
    expect(mt.isFollowed(list, 'wnba', 'LV')).toBe(true);
  });

  it('a missing teams_index.json means no teams for that sport, never an error', async () => {
    const mt = await import('../../components/fo-shared/myTeams');
    const notFound = (async () => ({ ok: false, json: async () => ({}) })) as unknown as typeof fetch;
    const offline = (async () => {
      throw new TypeError('Failed to fetch');
    }) as unknown as typeof fetch;
    await expect(mt.loadTeamsIndex('nba', '', notFound)).resolves.toEqual([]);
    await expect(mt.loadTeamsIndex('nba', '', offline)).resolves.toEqual([]);
    expect(mt.teamsIndexUrl('wnba', '/front-office')).toBe('/front-office/wnba/data/teams_index.json');
  });

  it('renders the follow button as a named toggle, and the highlight with a non-colour cue', async () => {
    const React = await import('react');
    const { renderToStaticMarkup } = await import('react-dom/server');
    const ui = await import('../../components/fo-shared');
    const button = renderToStaticMarkup(
      React.createElement(ui.FollowButton, { sport: 'nba', team: 'BOS', teamName: 'Boston Celtics' }),
    );
    expect(button).toContain('aria-pressed="false"');
    expect(button).toContain('aria-label="Follow Boston Celtics"');
    expect(ui.followButtonLabel(true, 'Boston Celtics')).toBe('Following');
    const mark = renderToStaticMarkup(React.createElement(ui.FollowedMark));
    expect(mark).toContain('Followed');
    expect(mark).toContain('aria-hidden="true"');
    expect(ui.followedRowProps(true)).toEqual({ className: 'fo-followed', 'data-followed': 'true' });
    expect(ui.followedRowProps(false)).toEqual({});
    expect(ui.FO_FOLLOWED_CSS).toMatch(/var\(--fo-accent\)/);
    expect(ui.FO_FOLLOWED_CSS).not.toMatch(/#[0-9a-f]{3,6}\b|rgb\(/i);
    expect(ui.followedPoint(true).radiusScale).toBeGreaterThan(1);
    const picker = renderToStaticMarkup(React.createElement(ui.TeamPicker, { sports: ['nba', 'nfl'] }));
    expect(picker).toContain('Your teams');
    expect(picker).toContain('<legend>NBA</legend>');
  });

  it('renders the detail panel narrow by default with a named widen toggle', async () => {
    const React = await import('react');
    const { renderToStaticMarkup } = await import('react-dom/server');
    const ui = await import('../../components/fo-shared');
    const html = renderToStaticMarkup(
      React.createElement(ui.DetailPanel, {
        target: { kind: 'game', id: 'g1' },
        onClose: () => {},
        title: 'BOS @ NYK',
      }),
    );
    expect(html).toContain('data-wide="false"');
    expect(html).toContain('data-testid="detail-panel-expand"');
    expect(html).toContain('aria-label="Widen the panel"');
    expect(html).toContain('aria-pressed="false"');
    expect(html).toMatch(/\[data-wide="true"\]\{width:min\(1400px,88vw\)\}/);
  });
});
