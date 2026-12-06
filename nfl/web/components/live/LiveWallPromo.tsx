'use client';

/**
 * Promotion for the Live wall (NFL_analytics#305).
 *
 * The 3+ threshold governs promotion only: the wall itself always renders
 * whatever is live, including one game or none. Promotion is two things, both
 * here:
 *   - `LiveWallBanner`, the banner on /matchups
 *   - `LiveWallNavBadge`, the count on the permanent nav entry
 *
 * Neither reads the feed. The banner publishes the count it was given to the
 * shared store and the nav badge reads it, so the nav never adds a request.
 */
import Link from 'next/link';
import { useEffect, useSyncExternalStore } from 'react';
import { LayoutGrid } from 'lucide-react';
import { WALL_PROMOTION_MIN } from '@/lib/live/wallRank';
import { liveGameCount, publishLiveGameCount, subscribeLiveGameCount } from '@/lib/live/liveWallCount';

export const LIVE_WALL_PATH = '/live-wall';

/** Publishes the live-game count for the nav badge. Renders nothing. */
export function PublishLiveGameCount({ count }: { count: number }) {
  useEffect(() => {
    publishLiveGameCount(count);
  }, [count]);
  return null;
}

export function LiveWallBanner({ liveCount }: { liveCount: number }) {
  if (liveCount < WALL_PROMOTION_MIN) return <PublishLiveGameCount count={liveCount} />;
  return (
    <>
      <PublishLiveGameCount count={liveCount} />
      <Link
        href={LIVE_WALL_PATH}
        data-testid="live-wall-banner"
        className="flex items-center gap-2.5 rounded-xl border border-emerald-500/30 bg-emerald-500/10 px-3.5 py-2.5 text-sm text-emerald-200 transition-colors hover:bg-emerald-500/20"
      >
        <LayoutGrid className="h-4 w-4 flex-shrink-0" aria-hidden="true" />
        <span>
          <strong className="font-bold text-white">{liveCount} games in progress.</strong> Open the Live wall to see them
          all at once, best game first.
        </span>
      </Link>
    </>
  );
}

/** The count on the nav entry: nothing until a live panel has published one. */
export function LiveWallNavBadge() {
  const count = useSyncExternalStore(
    subscribeLiveGameCount,
    liveGameCount,
    () => 0,
  );
  if (count < 1) return null;
  return (
    <span
      data-testid="live-wall-nav-count"
      className="ml-1.5 rounded-full bg-rose-500/20 px-1.5 py-0.2 font-mono text-[11px] font-bold text-rose-200 sm:text-[10px]"
    >
      {count} live
    </span>
  );
}
