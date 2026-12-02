import React from 'react';
import Link from 'next/link';

export const metadata = {
  title: 'Rotation Analysis Methodology | NBA Analytics',
  description: 'How the team rotation analysis is built. This page is being written.',
};

// Placeholder: NBA_analytics#306 (W5) replaces this with the full methodology.
export default function RotationsMethodologyPage() {
  return (
    <div className="max-w-3xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-4">
      <p className="text-sm">
        <Link href="/rotations" className="font-medium text-indigo-400 hover:underline">
          Rotation analysis
        </Link>
      </p>
      <h1 className="text-2xl font-bold text-slate-100">Rotation analysis: methodology</h1>
      <p className="text-sm text-slate-300 leading-relaxed">
        The methodology for the rotation analysis is being written. It will explain how stints are
        built, how pairings are checked before they appear as cards, and how the explorer computes
        its unadjusted splits.
      </p>
    </div>
  );
}
