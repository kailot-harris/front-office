'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useEffect } from 'react';
import { LEADERS_TARGET } from '@/lib/leadersTarget';

/**
 * The old /hot-players address. The site is a static export, so there is no server redirect:
 * the page's meta refresh covers visitors without script, this replaces the history entry for
 * everyone else, and the link is there if both fail.
 */
export function HotPlayersRedirect() {
  const router = useRouter();
  useEffect(() => {
    router.replace(LEADERS_TARGET);
  }, [router]);
  return (
    <p className="text-sm text-slate-400">
      <Link href={LEADERS_TARGET} className="text-indigo-400 underline underline-offset-2">
        Hot Players is now part of League Leaders
      </Link>
    </p>
  );
}
