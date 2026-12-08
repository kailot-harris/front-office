/**
 * Shared ESPN fetch (front-office#268): retry once after a backoff, then give up quietly,
 * and one request per URL (date) however many callers ask at once.
 */
import { afterEach, describe, expect, it, vi } from 'vitest';
import { createSharedFetcher, type FetchLike, LIVE_SCORES_UNAVAILABLE, RETRY_BACKOFF_MS, SHARE_MS } from '@/lib/live/scoreboardFetch';
import { scoreboardUrl } from '@/lib/live/espnAdapter';

const URL_A = scoreboardUrl('https://site.api.espn.com', '20261207');
const URL_B = scoreboardUrl('https://site.api.espn.com', '20261208');

const okResponse = (body: unknown) => ({ ok: true, status: 200, json: async () => body }) as unknown as Response;
const badResponse = (status: number) => ({ ok: false, status, json: async () => ({}) }) as unknown as Response;

function setup(fetchImpl: FetchLike) {
  let clock = 0;
  const sleeps: number[] = [];
  const fn = vi.fn(fetchImpl);
  const fetcher = createSharedFetcher({
    fetchImpl: fn,
    now: () => clock,
    sleep: async (ms) => {
      sleeps.push(ms);
    },
  });
  return { fn, fetcher, sleeps, advance: (ms: number) => (clock += ms) };
}

afterEach(() => vi.restoreAllMocks());

describe('retry once', () => {
  it('retries a network failure once after the backoff and returns the second response', async () => {
    let calls = 0;
    const { fn, fetcher, sleeps } = setup(async () => {
      calls += 1;
      if (calls === 1) throw new TypeError('Failed to fetch');
      return okResponse({ events: [] });
    });
    await expect(fetcher.getJson(URL_A)).resolves.toEqual({ events: [] });
    expect(fn).toHaveBeenCalledTimes(2);
    expect(sleeps).toEqual([RETRY_BACKOFF_MS]);
  });

  it('retries a non-OK status once', async () => {
    const responses = [badResponse(429), okResponse({ events: [1] })];
    const { fn, fetcher } = setup(async () => responses.shift()!);
    await expect(fetcher.getJson(URL_A)).resolves.toEqual({ events: [1] });
    expect(fn).toHaveBeenCalledTimes(2);
  });

  it('gives up after the single retry, without logging an error or warning', async () => {
    const error = vi.spyOn(console, 'error');
    const warn = vi.spyOn(console, 'warn');
    const { fn, fetcher, sleeps } = setup(async () => {
      throw new TypeError('Failed to fetch');
    });
    await expect(fetcher.getJson(URL_A)).rejects.toThrow('Failed to fetch');
    expect(fn).toHaveBeenCalledTimes(2);
    expect(sleeps).toHaveLength(1);
    expect(error).not.toHaveBeenCalled();
    expect(warn).not.toHaveBeenCalled();
  });

  it('does not retry a success', async () => {
    const { fn, fetcher, sleeps } = setup(async () => okResponse({ events: [] }));
    await fetcher.getJson(URL_A);
    expect(fn).toHaveBeenCalledTimes(1);
    expect(sleeps).toEqual([]);
  });

  it('sends a plain GET (no custom headers, so no CORS preflight)', async () => {
    const { fn, fetcher } = setup(async () => okResponse({ events: [] }));
    await fetcher.getJson(URL_A);
    const init = fn.mock.calls[0][1];
    expect(init?.headers).toBeUndefined();
    expect(init?.method ?? 'GET').toBe('GET');
  });
});

describe('dedupe: each date fetched at most once', () => {
  it('shares one in-flight request between concurrent callers for the same date', async () => {
    const { fn, fetcher } = setup(async () => okResponse({ events: [] }));
    const [a, b, c] = await Promise.all([fetcher.getJson(URL_A), fetcher.getJson(URL_A), fetcher.getJson(URL_A)]);
    expect(fn).toHaveBeenCalledTimes(1);
    expect(a).toBe(b);
    expect(b).toBe(c);
  });

  it('fetches different dates separately, once each', async () => {
    const { fn, fetcher } = setup(async () => okResponse({ events: [] }));
    await Promise.all([fetcher.getJson(URL_A), fetcher.getJson(URL_B), fetcher.getJson(URL_A), fetcher.getJson(URL_B)]);
    expect(fn.mock.calls.map((c) => c[0]).sort()).toEqual([URL_A, URL_B]);
  });

  it('reuses a settled response inside the share window and refetches after it (for polling)', async () => {
    const { fn, fetcher, advance } = setup(async () => okResponse({ events: [] }));
    await fetcher.getJson(URL_A);
    advance(SHARE_MS - 1);
    await fetcher.getJson(URL_A);
    expect(fn).toHaveBeenCalledTimes(1);
    advance(1);
    await fetcher.getJson(URL_A);
    expect(fn).toHaveBeenCalledTimes(2);
  });

  it('shares a failure too: concurrent callers cost one request plus one retry, not two each', async () => {
    const { fn, fetcher } = setup(async () => {
      throw new TypeError('Failed to fetch');
    });
    const results = await Promise.allSettled([fetcher.getJson(URL_A), fetcher.getJson(URL_A)]);
    expect(results.map((r) => r.status)).toEqual(['rejected', 'rejected']);
    expect(fn).toHaveBeenCalledTimes(2);
  });
});

it('fallback text matches the issue wording', () => {
  expect(LIVE_SCORES_UNAVAILABLE).toBe('Live scores unavailable; showing last published results');
});
