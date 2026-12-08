import React from 'react';
import Link from 'next/link';
import { DataStamp } from '@/components/DataStamp';

/**
 * Shared shell for the methodology sub-pages added by the 2026-12 copy audit.
 * Text that used to sit on a main page (model names, formulas, file names, caveats)
 * lives here word for word, so the main page can stay short.
 */
export function MethodologyPage({
  title,
  intro,
  backHref,
  backLabel,
  generatedAt,
  source,
  children,
}: {
  title: string;
  intro?: React.ReactNode;
  backHref: string;
  backLabel: string;
  /** The page's payload generated_at; with source, shows the freshness line under the h1 (#267). */
  generatedAt?: string | null;
  source?: string;
  children: React.ReactNode;
}) {
  return (
    <div className="max-w-4xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-8">
      <div className="space-y-2">
        <p className="text-xs">
          <Link href={backHref} className="text-emerald-400 hover:underline">
            ← {backLabel}
          </Link>
          {backHref !== '/' && (
            <>
              {' · '}
              <Link href="/methodology/" className="text-emerald-400 hover:underline">
                All methodology
              </Link>
            </>
          )}
        </p>
        <h1 className="text-2xl font-bold text-white tracking-tight">{title}</h1>
        {source && <DataStamp generatedAt={generatedAt} source={source} />}
        {intro && <p className="text-sm text-slate-400 leading-relaxed">{intro}</p>}
      </div>
      {children}
    </div>
  );
}

export function MethodologySection({
  id,
  title,
  children,
}: {
  id: string;
  title: string;
  children: React.ReactNode;
}) {
  return (
    <section id={id} className="scroll-mt-20 space-y-2">
      <h2 className="text-lg font-semibold text-slate-100">{title}</h2>
      <div className="space-y-3 text-sm text-slate-400 leading-relaxed">{children}</div>
    </section>
  );
}

/** Small "Methodology →" link used in page headers and drawers. */
export function MethodologyLink({ href, children }: { href: string; children?: React.ReactNode }) {
  return (
    <Link href={href} className="inline-flex min-h-6 items-center text-emerald-400 underline underline-offset-2 decoration-emerald-400/60 hover:decoration-emerald-400 whitespace-nowrap">
      {children ?? 'Methodology →'}
    </Link>
  );
}

/**
 * Compact closed-by-default drawer for a line or two of "how to read" detail
 * inside a card header or under a chart. Native <details>, so it works in
 * server and client components and needs no JavaScript.
 */
export function InlineDrawer({
  summary = 'How to read',
  className = '',
  children,
}: {
  summary?: string;
  className?: string;
  children: React.ReactNode;
}) {
  return (
    <details className={`group text-xs text-slate-400 ${className}`}>
      <summary className="cursor-pointer select-none text-slate-500 hover:text-slate-300 list-none inline-flex items-center gap-1">
        <span className="transition-transform group-open:rotate-90">›</span> {summary}
      </summary>
      <div className="mt-1 leading-relaxed">{children}</div>
    </details>
  );
}
