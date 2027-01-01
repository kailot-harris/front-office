import React from 'react';

/**
 * Stands where payroll, salary, luxury-tax and surplus figures were (MLB-Analytics#351).
 * The published sheet cites no source, so no page shows its numbers until it is rebuilt.
 */
export function PayrollUnderConstruction() {
  return (
    <div
      data-testid="payroll-under-construction"
      className="rounded-xl border border-amber-500/30 bg-surface-raised/50 p-5 text-sm text-slate-300"
    >
      <p className="font-bold text-amber-300">Under construction</p>
      <p className="mt-1">
        Club payroll, player salary, tax bill and surplus figures are off this site while we rebuild them from sources we can
        cite.
      </p>
    </div>
  );
}
