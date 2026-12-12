import React from 'react';
import { describe, expect, it } from 'vitest';
import { render, screen } from '@testing-library/react';
import { PlayerName, playerNameClass } from '@/components/playerDetail/PlayerName';

// WCAG 2.5.8: a name that opens the player panel is at least 24x24 CSS px (axe target-size).
describe('PlayerName target size', () => {
  it('grows an inline name to 24 px without moving the line (py-1 -my-1) and sets a minimum width', () => {
    const cls = playerNameClass('relative z-20');
    for (const c of ['inline-block', 'py-1', '-my-1', 'min-w-6', 'relative', 'z-20']) expect(cls.split(' ')).toContain(c);
  });

  it('leaves callers that size the name themselves alone, apart from the minimum width', () => {
    for (const own of ['py-2 px-3 font-sans', 'inline-flex items-center min-h-6', 'block truncate', 'mt-1 text-xs']) {
      const cls = playerNameClass(own).split(' ');
      expect(cls).toContain('min-w-6');
      expect(cls).not.toContain('-my-1');
    }
  });

  it('applies to the link form too', () => {
    render(<PlayerName id="14880" name="Kirk Cousins" />);
    const el = screen.getByText('Kirk Cousins');
    expect(el.tagName).toBe('A');
    expect(el.className.split(' ')).toEqual(expect.arrayContaining(['inline-block', 'py-1', '-my-1', 'min-w-6']));
  });
});
