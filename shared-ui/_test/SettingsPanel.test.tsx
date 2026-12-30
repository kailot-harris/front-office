// @vitest-environment jsdom
import React from 'react';
import { hydrateRoot, type Root } from 'react-dom/client';
import { renderToString } from 'react-dom/server';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { SettingsButton } from '../../components/fo-shared/SettingsPanel';
import { SiteSearchHeader } from '../../components/fo-shared/SiteSearch';
import { ScoreViewProvider, useScoreView } from '../../components/fo-shared/ScoreViewContext';
import { FO_TEAMS_KEY, readMyTeams, writeMyTeams } from '../../components/fo-shared/myTeams';
import { SETTINGS_KEYS, type FoSettingsStore } from '../../components/fo-shared/settingsKeys';

/**
 * The gear button and settings panel (NBA_analytics#644). SYNCED FILE: source
 * front-office/shared-ui/_test/, copied by front-office/tools/sync-fo-shared-ui.mjs.
 * Never edit a sport repo copy.
 */

/** Same contract as assets/fo-settings.js (tested in the front-office repo), without a page. */
function installStore(seed: Record<string, string | number> = {}) {
  const values = new Map<string, string | number>(Object.entries(seed));
  const announce = (key: string | null) =>
    window.dispatchEvent(new CustomEvent('fo-settings-change', { detail: { key, value: null } }));
  const store = {
    get: (key: string) => values.get(key) ?? SETTINGS_KEYS[key].default,
    set: (key: string, value: string | number | null) => {
      const entry = SETTINGS_KEYS[key];
      const v = value === '' || value === null ? entry.default : entry.min === undefined ? value : Number(value);
      if (v === entry.default) values.delete(key);
      else values.set(key, v);
      announce(key);
    },
    reset: () => {
      values.clear();
      announce(null);
    },
  };
  window.foSettings = store as unknown as FoSettingsStore;
  return values;
}

const TEAMS = [
  { sport: 'nba' as const, team: 'BOS' },
  { sport: 'nfl' as const, team: 'KC' },
];
const gear = () => screen.getByRole('button', { name: 'Settings' });
const open = () => {
  gear().focus();
  fireEvent.click(gear());
  return screen.getByRole('dialog', { name: 'Settings' });
};
const pick = (group: string, option: string) =>
  fireEvent.click(within(screen.getByRole('group', { name: group })).getByRole('radio', { name: option }));

beforeEach(() => {
  vi.stubGlobal('fetch', vi.fn(async (url: string) => ({
    ok: true,
    json: async () => ({ teams: String(url).includes('/nba/') ? [{ team: 'BOS', name: 'Boston Celtics' }] : [{ team: 'KC', name: 'Kansas City Chiefs' }] }),
  })));
});
afterEach(() => {
  cleanup();
  delete window.foSettings;
  window.localStorage.clear();
  vi.unstubAllGlobals();
});

describe('settings gear', () => {
  it('is in the app header beside the search, closed', () => {
    installStore();
    render(<SiteSearchHeader sport="nba" />);
    const button = within(screen.getByRole('banner')).getByRole('button', { name: 'Settings' });
    expect(button.getAttribute('aria-expanded')).toBe('false');
    expect(button.getAttribute('aria-haspopup')).toBe('dialog');
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('is hidden in the server HTML and while the settings store is missing', () => {
    installStore();
    expect(renderToString(<SettingsButton />)).toMatch(/<button[^>]* hidden=""/);
    delete window.foSettings;
    render(<SettingsButton />);
    expect(screen.queryByRole('button', { name: 'Settings' })).toBeNull();
    act(() => {
      installStore();
      window.dispatchEvent(new CustomEvent('fo-settings-change', { detail: { key: null, value: null } }));
    });
    expect(gear()).toBeTruthy();
  });

  it('opens a modal dialog outside the header and focuses inside it', () => {
    installStore();
    render(<SiteSearchHeader sport="nba" />);
    const dialog = open();
    expect(dialog.getAttribute('aria-modal')).toBe('true');
    expect(screen.getByRole('banner').contains(dialog)).toBe(false);
    expect(dialog.contains(document.activeElement)).toBe(true);
    expect(gear().getAttribute('aria-expanded')).toBe('true');
  });

  it('leaves the page scrollbar alone, so opening shifts nothing', () => {
    installStore();
    render(<SettingsButton />);
    open();
    expect(document.body.style.overflow).toBe('');
  });

  it('Escape, the Close button and a click outside close it and give focus back to the gear', () => {
    installStore();
    render(<SettingsButton />);
    const ways: Array<(d: HTMLElement) => void> = [
      (d) => fireEvent.keyDown(d, { key: 'Escape' }),
      (d) => fireEvent.click(within(d).getByRole('button', { name: 'Close' })),
      () => fireEvent.click(screen.getByTestId('settings-backdrop')),
    ];
    for (const close of ways) {
      close(open());
      expect(screen.queryByRole('dialog')).toBeNull();
      expect(document.activeElement).toBe(gear());
    }
  });

  it('keeps Tab and Shift+Tab inside the dialog', () => {
    installStore();
    render(<SettingsButton />);
    const dialog = open();
    const first = within(dialog).getByRole('button', { name: 'Close' });
    const last = within(dialog).getByRole('button', { name: 'Reset everything' });
    last.focus();
    fireEvent.keyDown(last, { key: 'Tab' });
    expect(document.activeElement).toBe(first);
    fireEvent.keyDown(first, { key: 'Tab', shiftKey: true });
    expect(document.activeElement).toBe(last);
  });
});

describe('settings panel controls', () => {
  it('shows this release’s settings, in order, and none from later ones', () => {
    installStore();
    render(<SettingsButton />);
    const dialog = open();
    expect(within(dialog).getAllByRole('heading').map((h) => h.textContent)).toEqual(['Settings', 'Appearance', 'Behavior', 'My teams']);
    expect(within(dialog).getAllByRole('group').map((g) => g.querySelector('legend')?.textContent)).toEqual(['Mode', 'Style', 'Motion', 'Icons', 'Score view']);
    const names = (group: string) =>
      within(within(dialog).getByRole('group', { name: group })).getAllByRole('radio').map((r) => r.closest('label')?.querySelector('.fo-set-name')?.textContent);
    expect(names('Mode')).toEqual(['Light', 'Dark', 'System']);
    expect(names('Style')).toEqual(['Marquee', 'Vermilion', 'Terracotta', 'Amber Press', 'Verdant', 'Lantern', 'Teal Current']);
    expect(names('Motion')).toEqual(['On', 'Off']);
    expect(names('Icons')).toEqual(['Set 1', 'Set 2', 'Off']);
    expect(names('Score view')).toEqual(['Raw', 'Percentile', 'Z-score']);
    expect(dialog.textContent).toContain('Saved in this browser only. No account.');
  });

  it('starts on the stored choices', () => {
    installStore({ 'fo-mode': 'dark', 'fo-theme': 'lantern', 'fo-motion': 'off', 'fo-icons': 'on', 'fo-temp': 3000, 'fo:score-view': 'z' });
    render(<SettingsButton />);
    const dialog = open();
    const checked = within(dialog).getAllByRole('radio', { checked: true }).map((r) => r.closest('label')?.querySelector('.fo-set-name')?.textContent);
    expect(checked).toEqual(['Dark', 'Lantern', 'Off', 'Set 1', 'Z-score']);
    const slider = within(dialog).getByRole('slider', { name: 'Color temperature' }) as HTMLInputElement;
    expect(slider.value).toBe('3000');
    expect(slider.getAttribute('aria-valuetext')).toBe('3000 kelvin, warmer');
  });

  it('each control writes to the store', () => {
    const values = installStore();
    render(<SettingsButton />);
    const dialog = open();
    pick('Mode', 'Dark');
    pick('Style', 'Verdant');
    pick('Motion', 'Off');
    pick('Icons', 'Set 2');
    pick('Score view', 'Percentile');
    const slider = within(dialog).getByRole('slider');
    fireEvent.change(slider, { target: { value: '9000' } });
    expect(Object.fromEntries(values)).toEqual({
      'fo-mode': 'dark', 'fo-theme': 'verdant', 'fo-motion': 'off', 'fo-icons': '2', 'fo:score-view': 'percentile', 'fo-temp': 9000,
    });
    expect(slider.getAttribute('aria-valuetext')).toBe('9000 kelvin, cooler');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Reset color temperature' }));
    pick('Mode', 'System');
    pick('Style', 'Marquee');
    pick('Motion', 'On');
    pick('Icons', 'Set 1');
    pick('Score view', 'Raw');
    expect(values.size).toBe(0);
  });

  it('follows a change made elsewhere on the page', () => {
    installStore();
    render(<SettingsButton />);
    open();
    act(() => window.foSettings?.set('fo-theme', 'current'));
    expect((screen.getByRole('radio', { name: 'Teal Current' }) as HTMLInputElement).checked).toBe(true);
  });
});

describe('the gear on a prerendered page', () => {
  it('hydrates without React replacing the server HTML', () => {
    const server = document.createElement('div');
    server.innerHTML = renderToString(<SettingsButton />);
    document.body.append(server);
    const gear = server.querySelector('button');
    const errors: unknown[] = [];
    let root: Root;
    act(() => { root = hydrateRoot(server, <SettingsButton />, { onRecoverableError: (e) => errors.push(e) }); });
    expect(errors).toEqual([]);
    expect(server.querySelector('button')).toBe(gear);
    act(() => root.unmount());
    server.remove();
  });
});

describe('my teams in the settings panel', () => {
  it('counts the teams, and Manage removes one and keeps focus in the list', async () => {
    installStore();
    writeMyTeams(TEAMS);
    render(<SettingsButton siteBase="/front-office" />);
    const dialog = open();
    expect(dialog.textContent).toContain('You follow 2 teams.');
    const manage = within(dialog).getByRole('button', { name: 'Manage' });
    expect(manage.getAttribute('aria-expanded')).toBe('false');
    fireEvent.click(manage);
    expect(manage.getAttribute('aria-expanded')).toBe('true');
    fireEvent.click(await within(dialog).findByRole('button', { name: 'Stop following Boston Celtics (NBA)' }));
    expect(readMyTeams()).toEqual([TEAMS[1]]);
    expect(dialog.textContent).toContain('You follow 1 team.');
    const other = await within(dialog).findByRole('button', { name: 'Stop following Kansas City Chiefs (NFL)' });
    await waitFor(() => expect(document.activeElement).toBe(other));
    fireEvent.click(other);
    expect(dialog.textContent).toContain('You are not following any teams.');
    expect(within(dialog).queryByRole('button', { name: 'Manage' })).toBeNull();
    await waitFor(() => expect(dialog.contains(document.activeElement)).toBe(true));
  });

  it('shows the team code when the names cannot be loaded', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => { throw new Error('offline'); }));
    installStore();
    writeMyTeams([TEAMS[0]]);
    render(<SettingsButton />);
    const dialog = open();
    fireEvent.click(within(dialog).getByRole('button', { name: 'Manage' }));
    expect(await within(dialog).findByRole('button', { name: 'Stop following BOS (NBA)' })).toBeTruthy();
  });
});

describe('reset everything', () => {
  const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

  it('asks first, and Cancel changes nothing', () => {
    const values = installStore({ 'fo-theme': 'lantern' });
    render(<SettingsButton />);
    const dialog = open();
    click('Reset everything');
    expect(values.get('fo-theme')).toBe('lantern');
    expect(dialog.contains(document.activeElement)).toBe(true);
    click('Cancel');
    expect(values.get('fo-theme')).toBe('lantern');
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Reset everything' }));
  });

  it('keeps the followed teams unless the second question is answered yes', () => {
    const values = installStore({ 'fo-theme': 'lantern' });
    writeMyTeams(TEAMS);
    render(<SettingsButton />);
    open();
    click('Reset everything');
    click('Reset settings');
    expect(values.size).toBe(0);
    expect(readMyTeams()).toEqual(TEAMS);
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Keep my teams' }));
    click('Keep my teams');
    expect(readMyTeams()).toEqual(TEAMS);

    click('Reset everything');
    click('Reset settings');
    click('Stop following all');
    expect(readMyTeams()).toEqual([]);
    expect(screen.getByRole('status').textContent).toBe('Settings reset. You no longer follow any teams.');
  });

  it('does not ask about teams when none are followed', () => {
    installStore({ 'fo-theme': 'lantern' });
    render(<SettingsButton />);
    open();
    click('Reset everything');
    click('Reset settings');
    expect(screen.queryByRole('button', { name: 'Stop following all' })).toBeNull();
    expect(screen.getByRole('status').textContent).toBe('Settings reset.');
    expect(window.localStorage.getItem(FO_TEAMS_KEY)).toBeNull();
  });
});

describe('score view from the settings panel', () => {
  function Page() {
    const { view, setView } = useScoreView();
    return <button type="button" onClick={() => setView('percentile')}>{`view ${view}`}</button>;
  }

  it('changes an open page at once, and the page’s own switcher changes the panel', () => {
    const values = installStore({ 'fo:score-view': 'percentile' });
    render(<><SettingsButton /><ScoreViewProvider launch={null}><Page /></ScoreViewProvider></>);
    expect(screen.getByText('view percentile')).toBeTruthy();
    open();
    pick('Score view', 'Z-score');
    expect(screen.getByText('view z')).toBeTruthy();
    fireEvent.click(screen.getByText('view z'));
    expect(values.get('fo:score-view')).toBe('percentile');
    expect((screen.getByRole('radio', { name: 'Percentile' }) as HTMLInputElement).checked).toBe(true);
    act(() => window.foSettings?.reset());
    expect(screen.getByText('view raw')).toBeTruthy();
  });

  it('keeps the view it was given when nothing is stored', () => {
    render(<ScoreViewProvider initialView="z" launch={null}><Page /></ScoreViewProvider>);
    expect(screen.getByText('view z')).toBeTruthy();
  });
});
