import { beforeEach, describe, expect, it } from 'vitest';
import { render, screen, fireEvent, cleanup } from '@testing-library/react';
import React from 'react';
import VariantsPage, { metadata } from '../../app/variants/page';

// The variants page shows projected wins and range only, so its copy must not
// send readers to playoff or title probabilities.

describe('variants page copy matches what the page shows', () => {
  beforeEach(() => {
    window.localStorage.clear();
    cleanup();
  });

  it('metadata description names projected wins and range only', () => {
    expect(metadata.description).toMatch(/projected wins and range/i);
    expect(metadata.description).not.toMatch(/playoff|title/i);
  });

  it('page text, including "How to read", names no playoff or title probabilities', () => {
    const { container } = render(<VariantsPage />);
    fireEvent.click(screen.getByRole('button', { name: /How to read this/i }));

    expect(container.textContent).toMatch(/projected wins and range in the divergence matrix/i);
    expect(container.textContent).not.toMatch(/playoff|title/i);
  });
});
