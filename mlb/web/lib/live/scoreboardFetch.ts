/**
 * The page-wide ESPN fetcher for MLB live views: the shared request budget's own fetcher
 * (createBudgetFetcher in components/fo-shared/liveBudget.js, front-office#350), not a new one.
 * It shares in-flight requests, reuses results younger than the caller's interval (never under
 * 5 s), shares results with other open tabs, and counts failures for the backoff.
 */
import { createBudgetFetcher, type BudgetFetcher } from '@/components/fo-shared/liveBudget';

export { LIVE_CREDIT } from '@/components/fo-shared/liveBudget';

/** Muted line shown when the live feed cannot be reached (the published results stay on the page). */
export const LIVE_DATA_UNAVAILABLE = 'Live data unavailable; showing last published results';

export const liveFetcher: BudgetFetcher = createBudgetFetcher();
