/**
 * The retired /hot-players address forwards to the League Leaders panel. The site
 * exports with trailingSlash: true, so the target is the page's own address,
 * /players/ (the meta refresh is a plain browser navigation; nothing adds the slash).
 */
import { describe, it, expect } from 'vitest';
import { LEADERS_TARGET } from '@/lib/leadersTarget';

describe('LEADERS_TARGET', () => {
  it('is /players/ (trailing slash), last 9 games, the leaders panel', () => {
    expect(LEADERS_TARGET).toBe('/players/?window=9#leaders');
  });
});
