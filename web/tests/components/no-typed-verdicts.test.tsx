/**
 * No typed model-performance verdicts: no harness result supports either
 * phrase, so neither the calibration chart nor the variants page may state it.
 */
import { describe, expect, it } from 'vitest';
import { render } from '@testing-library/react';
import VariantsPage from '../../app/variants/page';
import CalibrationCurve from '../../components/CalibrationCurve';
import { diagnostics } from '../helpers/datasets';

const TYPED_VERDICTS = /High Reliability Deciles|Optimal via Walk-Forward Validation/i;

describe('typed model verdicts', () => {
  it.each([
    ['the published bins', diagnostics().calibration_curve],
    ['no bins', []],
  ])('are absent from the calibration chart with %s', (_label, bins) => {
    const { container } = render(<CalibrationCurve bins={bins} />);
    expect(container.textContent).toContain('Evaluated over 10 deciles of predicted win probabilities');
    expect(container.textContent).not.toMatch(TYPED_VERDICTS);
  });

  it('are absent from the variants page', () => {
    const { container } = render(<VariantsPage />);
    expect(container.textContent).toContain('Formula: P(final)');
    expect(container.textContent).not.toMatch(TYPED_VERDICTS);
  });
});
