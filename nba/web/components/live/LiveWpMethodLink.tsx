import React from 'react';
import Link from 'next/link';

/**
 * "How this is computed" (front-office#352): every place that shows a live win probability
 * links to the live model's methodology section (app/matchups/methodology/page.tsx, the
 * MethodologySection with id="live").
 */
export const LIVE_WP_METHOD_HREF = '/matchups/methodology/#live';
export const LIVE_WP_METHOD_TEXT = 'How this is computed';

export function LiveWpMethodLink({ testId, className = '' }: { testId?: string; className?: string }) {
  return (
    <Link
      href={LIVE_WP_METHOD_HREF}
      data-testid={testId}
      className={`text-[11px] underline underline-offset-2 hover:no-underline ${className}`}
      style={{ color: 'var(--fo-link, var(--fo-accent-text))' }}
    >
      {LIVE_WP_METHOD_TEXT}
    </Link>
  );
}
