/**
 * Rotation & Bullpen client (front-office#290): the three sections render from the payload, a club
 * with no rows shows honest empty states, a missing payload says so, and no forbidden terms appear.
 */
import { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { RotationBullpenClient } from '@/components/rotationBullpen/RotationBullpenClient';
import { sampleDataset } from '../fixtures/rotationBullpen/sample';
import { FORBIDDEN_TERMS } from '../helpers/forbiddenTerms';

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

let host: HTMLDivElement;
let root: Root;
beforeEach(() => {
  host = document.createElement('div');
  document.body.appendChild(host);
  root = createRoot(host);
});
afterEach(() => {
  act(() => root.unmount());
  host.remove();
});
const render = (el: JSX.Element) => act(() => root.render(el));
const pick = (team: string) => {
  const sel = host.querySelector<HTMLSelectElement>('#rb-team')!;
  act(() => {
    sel.value = team;
    sel.dispatchEvent(new Event('change', { bubbles: true }));
  });
};

describe('RotationBullpenClient', () => {
  it('shows rotation, bullpen roles and lineups for the chosen club', () => {
    render(<RotationBullpenClient data={sampleDataset} />);
    pick('KC');
    const rot = host.querySelector('[data-testid="rb-rotation"]')!;
    expect(rot.textContent).toContain('Starter One');
    expect(rot.textContent).toContain('5.2');
    expect(rot.textContent).toContain('4 days');
    expect(rot.textContent).toContain('Plus 3 starts');

    const pen = host.querySelector('[data-testid="rb-bullpen"]')!;
    const roles = Array.from(pen.querySelectorAll('tbody tr')).map((r) => r.getAttribute('data-role'));
    expect(roles).toEqual(['closer', 'setup', 'middle']);
    expect(pen.textContent).toContain('1.91');
    expect(pen.textContent).toContain('9th+');

    const lu = host.querySelector('[data-testid="rb-lineups"]')!;
    expect(lu.textContent).toContain('Against right-handed starters');
    expect(lu.textContent).toContain('Lefty Bat');
    expect(lu.textContent).toContain('Righty Bat');
    expect(lu.querySelectorAll('[data-platoon="true"]')).toHaveLength(1);
    expect(host.textContent).toContain('1 of 7 games could not be read');
  });

  it('shows empty states for a club with no rows', () => {
    render(<RotationBullpenClient data={sampleDataset} />);
    pick('ATH');
    expect(host.querySelectorAll('[data-testid="rb-empty"]')).toHaveLength(3);
  });

  it('says the data is not published when the payload is missing', () => {
    render(<RotationBullpenClient data={null} />);
    expect(host.textContent).toContain('has not been published yet');
  });

  it('uses no forbidden terms (CLAUDE.md term policy)', () => {
    render(<RotationBullpenClient data={sampleDataset} />);
    pick('KC');
    expect(host.textContent ?? '').not.toMatch(FORBIDDEN_TERMS);
  });
});
