import React from 'react';
import { PayrollUnderConstruction } from '@/components/PayrollUnderConstruction';

export const metadata = {
  title: { absolute: 'MLB Payroll & Cap (under construction) | MLB Analytics' },
  description: 'The MLB payroll and luxury tax page is being rebuilt from citable sources.',
};

export default function CapSheetPage() {
  return (
    <div className="min-h-screen bg-surface text-slate-100 p-4 md:p-8">
      <div className="max-w-3xl mx-auto space-y-4">
        <h1 className="text-2xl md:text-3xl font-extrabold text-white tracking-tight">
          <span className="text-sky-400">MLB</span> Payroll &amp; Luxury Tax
        </h1>
        <PayrollUnderConstruction />
      </div>
    </div>
  );
}
