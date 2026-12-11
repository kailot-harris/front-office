'use client';

import React from 'react';

/**
 * The row after a progressively rendered table's drawn rows (lib/useProgressiveRows.ts).
 * Scrolling near it draws the next rows; its button draws them all at once for keyboard
 * and screen-reader users.
 */
export function ProgressiveSentinelRow({
  sentinelRef,
  colSpan,
  remaining,
  onShowAll,
  noun,
  testId,
}: {
  sentinelRef: React.RefObject<HTMLTableRowElement>;
  colSpan: number;
  remaining: number;
  onShowAll: () => void;
  noun: string;
  testId: string;
}) {
  return (
    <tr ref={sentinelRef} data-testid={testId}>
      <td colSpan={colSpan} className="py-3 px-4 text-center">
        <button
          type="button"
          onClick={onShowAll}
          className="text-xs font-semibold text-slate-300 underline underline-offset-2 hover:text-white"
        >
          Show all ({remaining.toLocaleString('en-US')} more {noun})
        </button>
      </td>
    </tr>
  );
}
