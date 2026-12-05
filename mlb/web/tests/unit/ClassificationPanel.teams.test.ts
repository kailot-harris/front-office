// @vitest-environment jsdom
import { act, createElement } from 'react';
import { createRoot } from 'react-dom/client';
import { afterEach, describe, expect, it } from 'vitest';
import type { ClassificationRow } from '@/lib/types';
import { getVariantComparison } from '@/lib/data';
import { ClassificationPanel, TEAM_ROWS_SHOWN, sortByAccuracyDesc } from '@/components/ClassificationPanel';

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const row = (label: string, games: number, accuracy: number | null): ClassificationRow =>
  ({ label, games, correct: 0, accuracy, smallSample: false }) as ClassificationRow;

let container: HTMLDivElement | null = null;
afterEach(() => {
  container?.remove();
  container = null;
});

describe('ClassificationPanel by-team table', () => {
  it('sorts highest accuracy first, then more games, then name, with missing accuracy last', () => {
    const sorted = sortByAccuracyDesc([
      row('C', 10, 0.5),
      row('missing', 10, null),
      row('B', 12, 0.5),
      row('A', 10, 0.5),
      row('top', 10, 0.7),
    ]);
    expect(sorted.map((r) => r.label)).toEqual(['top', 'B', 'A', 'C', 'missing']);
  });

  it('shows the top 10 teams until expanded, and leaves the other breakdowns whole', () => {
    const report = getVariantComparison()!.populations[0].variants[0].classification!;
    const teams = report.breakdowns.team;
    expect(teams.length).toBeGreaterThan(TEAM_ROWS_SHOWN);
    const expectedTop = sortByAccuracyDesc(teams).slice(0, TEAM_ROWS_SHOWN).map((r) => r.label);

    container = document.createElement('div');
    document.body.appendChild(container);
    const root = createRoot(container);
    act(() => root.render(createElement(ClassificationPanel, { report, title: 'Test' })));

    const teamTable = () =>
      Array.from(container!.querySelectorAll('h4')).find((h) => h.textContent === 'By team')!.closest('div.bg-surface')!;
    const teamLabels = () => Array.from(teamTable().querySelectorAll('tbody tr td:first-child span:first-child')).map((s) => s.textContent);

    expect(teamLabels()).toEqual(expectedTop);
    const toggle = teamTable().querySelector<HTMLButtonElement>('[data-breakdown-toggle="By team"]')!;
    expect(toggle.textContent).toBe(`Show all ${teams.length} teams`);
    expect(toggle.getAttribute('aria-expanded')).toBe('false');

    act(() => toggle.click());
    expect(teamLabels()).toHaveLength(teams.length);
    expect(toggle.textContent).toBe(`Show top ${TEAM_ROWS_SHOWN} only`);

    act(() => toggle.click());
    expect(teamLabels()).toHaveLength(TEAM_ROWS_SHOWN);
    // Only the team table is shortened.
    expect(container.querySelectorAll('[data-breakdown-toggle]')).toHaveLength(1);
    act(() => root.unmount());
  });
});
