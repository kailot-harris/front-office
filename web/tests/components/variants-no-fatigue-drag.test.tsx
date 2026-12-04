/**
 * The variants page must not claim that the production Elo component uses a
 * fatigue drag term: the live ensemble (team_ratings_engine.R) does not fold
 * fatigue into Elo's margin, so the sentence was false when published.
 */
import { describe, expect, it } from 'vitest';
import { render } from '@testing-library/react';
import VariantsClient from '../../components/VariantsClient';
import { diagnostics } from '../helpers/datasets';

describe('variants page fatigue claim', () => {
  it('does not state that the Elo component uses a fatigue drag term', () => {
    const { container } = render(<VariantsClient data={diagnostics()} />);
    expect(container.textContent).not.toMatch(/fatigue drag/i);
  });
});
