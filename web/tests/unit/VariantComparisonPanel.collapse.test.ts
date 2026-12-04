// @vitest-environment jsdom
import { act, createElement } from 'react';
import { createRoot } from 'react-dom/client';
import { afterEach, describe, expect, it } from 'vitest';
import type { VariantComparison } from '@/lib/types';
import { getVariantComparison } from '@/lib/data';
import { VariantComparisonPanel } from '@/components/VariantComparisonPanel';

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

// The published payload, with its one non-production variant placed in a
// second family next to a copy of itself, so the panel has two families.
function twoFamilyPayload(): VariantComparison {
  const data = getVariantComparison()!;
  const pop = data.populations[0];
  const other = pop.variants.find((v) => v.provenance !== 'production')!;
  return {
    ...data,
    populations: [
      {
        ...pop,
        variants: [
          ...pop.variants.map((v) => (v.id === other.id ? { ...v, family: 'Family one' } : v)),
          { ...other, id: `${other.id}_copy`, family: 'Family two' },
        ],
      },
    ],
  };
}

let container: HTMLDivElement | null = null;
afterEach(() => {
  container?.remove();
  container = null;
});

describe('VariantComparisonPanel family collapse', () => {
  it('hides and shows a family with its toggle, in the table and the cards, and leaves production alone', () => {
    const payload = twoFamilyPayload();
    const otherId = payload.populations[0].variants.find((v) => v.family === 'Family one')!.id;
    container = document.createElement('div');
    document.body.appendChild(container);
    const root = createRoot(container);
    act(() => root.render(createElement(VariantComparisonPanel, { comparison: payload })));

    const rowCount = () => container!.querySelectorAll(`[data-variant-row="${otherId}"]`).length;
    const cardCount = () => container!.querySelectorAll(`[data-variant-card="${otherId}"]`).length;
    expect(rowCount()).toBe(1);
    expect(cardCount()).toBe(1);

    const toggle = container.querySelector<HTMLButtonElement>('[data-family-toggle="Family one"]')!;
    act(() => toggle.click());
    expect(rowCount()).toBe(0);
    expect(cardCount()).toBe(0);
    expect(container.querySelectorAll('[data-family-toggle="Family one"][aria-expanded="false"]')).toHaveLength(2);
    // The other family and the pinned production row stay visible.
    expect(container.querySelectorAll(`[data-variant-row="${otherId}_copy"]`)).toHaveLength(1);
    expect(container.querySelectorAll('[data-variant-row="starting_pitcher_elo"]')).toHaveLength(1);

    act(() => toggle.click());
    expect(rowCount()).toBe(1);
    expect(cardCount()).toBe(1);
    act(() => root.unmount());
  });
});
