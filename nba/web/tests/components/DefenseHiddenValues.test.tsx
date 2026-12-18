/**
 * front-office#336: the Defense page's rim shot share shift and D-RAPM follow the owner's
 * reliability rule. A hidden value reads "Not enough data yet this season" on the list,
 * the scatter and the player panel (PlayerPanel.test.tsx); nothing stands in for it.
 */
import fs from 'fs';
import path from 'path';
import React from 'react';
import { describe, expect, it, vi } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { DefenseClient } from '@/components/DefenseClient';
import { VersatilityScatter } from '@/components/VersatilityScatter';
import {
  NOT_ENOUGH_DATA_TEXT,
  compareGated,
  gatedDefenseValue,
  type DefensiveProfile,
} from '@/lib/defenseTypes';

const file = JSON.parse(
  fs.readFileSync(path.join(__dirname, '..', '..', 'public', 'data', 'defensive_metrics.json'), 'utf8'),
) as { profiles: DefensiveProfile[] };
const base = file.profiles[0];
const hidden = (p: DefensiveProfile): DefensiveProfile => ({
  ...p,
  rimDeterrenceIndex: null,
  rimDeterrenceIndexStatus: 'hidden',
  dRapm: null,
  dRapmStatus: 'hidden',
});

describe('gatedDefenseValue', () => {
  it('hidden: no value, the hidden text', () => {
    const g = gatedDefenseValue(hidden(base), 'rimDeterrenceIndex');
    expect(g).toMatchObject({ status: 'hidden', value: null, text: NOT_ENOUGH_DATA_TEXT, note: null });
  });
  it('a value with a hidden status is still hidden (never shown)', () => {
    const g = gatedDefenseValue({ ...base, rimDeterrenceIndex: -4, rimDeterrenceIndexStatus: 'hidden' }, 'rimDeterrenceIndex');
    expect(g.text).toBe(NOT_ENOUGH_DATA_TEXT);
  });
  it('early read: signed value in pp with the sample; ranked: the value alone', () => {
    const e = gatedDefenseValue({ ...base, rimDeterrenceIndex: 1.5, rimDeterrenceIndexStatus: 'early_read', rimDeterrenceIndexSample: 900 }, 'rimDeterrenceIndex');
    expect(e.text).toBe('+1.5 pp');
    expect(e.note).toBe('early read, 900 opponent shots faced on the floor');
    const r = gatedDefenseValue({ ...base, dRapm: -0.5, dRapmStatus: 'ranked' }, 'dRapm');
    expect(r).toMatchObject({ text: '-0.50', note: null });
  });
  it('sort order: ranked by value, then early reads by sample, then hidden', () => {
    const rows = [
      gatedDefenseValue(hidden(base), 'rimDeterrenceIndex'),
      gatedDefenseValue({ ...base, rimDeterrenceIndex: 2, rimDeterrenceIndexStatus: 'early_read', rimDeterrenceIndexSample: 10 }, 'rimDeterrenceIndex'),
      gatedDefenseValue({ ...base, rimDeterrenceIndex: 1, rimDeterrenceIndexStatus: 'ranked' }, 'rimDeterrenceIndex'),
      gatedDefenseValue({ ...base, rimDeterrenceIndex: -3, rimDeterrenceIndexStatus: 'ranked' }, 'rimDeterrenceIndex'),
    ].sort((a, b) => compareGated(a, b, true));
    expect(rows.map((g) => g.text)).toEqual(['-3.0 pp', '+1.0 pp', '+2.0 pp', NOT_ENOUGH_DATA_TEXT]);
  });
});

describe('Defense list and scatter with hidden values', () => {
  const profiles = file.profiles.slice(0, 20).map(hidden);

  it('list sorted by rim share or D-RAPM: every hidden row reads the hidden text', () => {
    render(<DefenseClient initialProfiles={profiles} seasonWindow={null} standardScores={null} />);
    const tabs = screen.getByRole('tablist', { name: 'Sort key' });
    for (const name of ['Rim share', 'D-RAPM']) {
      within(tabs).getByRole('tab', { name }).click();
    }
    within(tabs).getByRole('tab', { name: 'Rim share' }).click();
    return screen.findAllByTestId('defense-list-hidden').then((rows) => {
      expect(rows).toHaveLength(profiles.length);
      for (const r of rows) expect(r).toHaveTextContent(NOT_ENOUGH_DATA_TEXT);
    });
  });

  it('scatter: no hidden value is plotted; the chart reads the hidden text', () => {
    const { container } = render(<VersatilityScatter profiles={profiles} selectedProfile={null} onSelectProfile={vi.fn()} />);
    expect(container.querySelector('svg circle')).toBeNull();
    expect(screen.getByTestId('versatility-scatter-hidden')).toHaveTextContent(NOT_ENOUGH_DATA_TEXT);
  });

  it('scatter: only shown rim values are plotted', () => {
    const mixed = profiles.map((p, i) =>
      i < 3 ? { ...p, versatilityScore: 70, rimDeterrenceIndex: -2, rimDeterrenceIndexStatus: 'ranked' as const } : p,
    );
    const { container } = render(<VersatilityScatter profiles={mixed} selectedProfile={null} onSelectProfile={vi.fn()} />);
    expect(container.querySelectorAll('svg circle')).toHaveLength(3);
  });
});
