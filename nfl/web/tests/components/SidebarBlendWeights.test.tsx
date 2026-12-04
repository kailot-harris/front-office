import { beforeEach, describe, expect, it, vi } from 'vitest';
import { render, screen } from '@testing-library/react';
import { Sidebar } from '../../components/Sidebar';

const { diagnostics } = vi.hoisted(() => ({
  diagnostics: { margin_sigma: 13.5 } as Record<string, unknown>,
}));

vi.mock('@/public/data/model_diagnostics.json', () => ({ default: diagnostics }));

vi.mock('next/navigation', () => ({
  usePathname: () => '/',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(),
}));

const blendValue = () => screen.getByText('Blend Weights').nextElementSibling?.textContent;

describe('Sidebar blend weights', () => {
  beforeEach(() => {
    window.localStorage.clear();
    delete diagnostics.ensemble_weights;
  });

  it('renders the two payload weights as whole percents', () => {
    diagnostics.ensemble_weights = { ridge_massey: 0.7, elo_dynamic: 0.3, ridge_massey_fallback: 1 };
    render(<Sidebar />);
    expect(blendValue()).toBe('70%/30%');
  });

  it('says "not available" when the payload has no weights', () => {
    render(<Sidebar />);
    expect(blendValue()).toBe('not available');
  });

  it('says "not available" when one weight is missing', () => {
    diagnostics.ensemble_weights = { ridge_massey: 0.5 };
    render(<Sidebar />);
    expect(blendValue()).toBe('not available');
  });
});
