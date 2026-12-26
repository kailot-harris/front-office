import '@testing-library/jest-dom/vitest';
import { cleanup, configure } from '@testing-library/react';
import { afterEach, vi } from 'vitest';
import React from 'react';
import { liveFetcher } from '@/lib/live/scoreboardFetch';
import { setLiveConfigOverride } from '@/lib/live/liveConfig';
import { parseLiveConfig } from '@/components/fo-shared/liveBudget';

// Component tests run with live switched on; the config fetch itself is covered in liveBudget.test.ts.
setLiveConfigOverride(parseLiveConfig({ enabled: true }));
import { clearPlayerPayloadCache } from '@/components/playerDetail/playerDetailData';

// findBy* and waitFor give up after 1 s by default. These tests stub every request, so that
// second measured only how fast the machine was, and a loaded CI runner failed tests whose
// page was about to appear (NFL_analytics#479). 10 s stays under the 15 s testTimeout
// (vitest.config.mts), so a missing element is still reported by name, not as a test timeout.
configure({ asyncUtilTimeout: 10_000 });

afterEach(() => cleanup());
// The live feed shares responses page-wide (front-office#268); each test is a fresh page.
afterEach(() => liveFetcher.clear());
// The player panel lives in ?player= (front-office#285) and caches its payloads; a test
// that opens it must not leave the next test with that query or those files.
afterEach(() => {
  if (typeof window !== 'undefined' && window.location.search) {
    window.history.replaceState(null, '', window.location.pathname + window.location.hash);
  }
  clearPlayerPayloadCache();
});

/**
 * `next/image` needs the Next build pipeline to resolve its loader, which does
 * not exist under vitest. GalleryClient is the only consumer; swap in a plain
 * <img> so the component's own logic (filtering, lightbox, download links) is
 * what gets exercised.
 */
vi.mock('next/image', () => ({
  default: ({ src, alt, ...rest }: Record<string, unknown>) =>
    React.createElement('img', { src, alt, ...rest }),
}));

/** Components rendered outside a Next router still call usePathname()/useRouter(). */
vi.mock('next/navigation', () => ({
  usePathname: () => '/',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), prefetch: vi.fn(), back: vi.fn() }),
  useSearchParams: () => new URLSearchParams(),
}));

/** jsdom has no layout engine, so chart components that measure DOM get zeros. */
if (!Element.prototype.getBoundingClientRect.call(document.body).width) {
  Element.prototype.getBoundingClientRect = function () {
    return { width: 800, height: 400, top: 0, left: 0, bottom: 400, right: 800, x: 0, y: 0, toJSON: () => ({}) } as DOMRect;
  };
}
