/**
 * Setup for the jsdom `components` project (vitest.config.mts). Adds the
 * @testing-library/jest-dom matchers (toHaveFocus, toBeInTheDocument, ...) to
 * vitest's expect, as in the NBA, NFL and WNBA repos. The synced shared-UI test
 * tests/components/StandardScores.test.tsx needs them (front-office#382).
 */
import '@testing-library/jest-dom/vitest';
