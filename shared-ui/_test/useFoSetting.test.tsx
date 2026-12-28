// @vitest-environment jsdom
import React from 'react';
import { renderToString } from 'react-dom/server';
import { afterEach, describe, expect, it } from 'vitest';
import { act, cleanup, render, screen } from '@testing-library/react';
import { useFoSetting } from '../../components/fo-shared/useFoSetting';
import type { FoSettingsStore } from '../../components/fo-shared/settingsKeys';

/**
 * useFoSetting (NBA_analytics#643). SYNCED FILE: source front-office/shared-ui/_test/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
const announce = () => act(() => void window.dispatchEvent(new CustomEvent('fo-settings-change')));

/** Stands in for assets/fo-settings.js, which has its own tests in the front-office repo. */
function installStore(values: Record<string, string | number>) {
  window.foSettings = {
    get: (key: string) => values[key],
    set: () => {},
    reset: () => {},
  } as unknown as FoSettingsStore;
}

function Probe() {
  const density = useFoSetting('fo-density');
  const kelvin = useFoSetting('fo-temp');
  return <p data-testid="p">{`${density || 'default'} ${kelvin}`}</p>;
}
const text = () => screen.getByTestId('p').textContent;

afterEach(() => {
  cleanup();
  delete window.foSettings;
});

describe('useFoSetting', () => {
  it('returns the stored choice', () => {
    installStore({ 'fo-density': 'compact', 'fo-temp': 3000 });
    render(<Probe />);
    expect(text()).toBe('compact 3000');
  });

  it('re-renders when a setting changes', () => {
    const values: Record<string, string | number> = { 'fo-density': '', 'fo-temp': 6500 };
    installStore(values);
    render(<Probe />);
    expect(text()).toBe('default 6500');
    values['fo-density'] = 'compact';
    announce();
    expect(text()).toBe('compact 6500');
  });

  it('gives the default without the store, and catches up when it loads', () => {
    render(<Probe />);
    expect(text()).toBe('default 6500');
    installStore({ 'fo-density': 'compact', 'fo-temp': 6500 });
    announce();
    expect(text()).toBe('compact 6500');
  });

  it('renders the default on the server, whatever this browser has stored', () => {
    installStore({ 'fo-density': 'compact', 'fo-temp': 3000 });
    expect(renderToString(<Probe />)).toContain('default 6500');
  });
});
