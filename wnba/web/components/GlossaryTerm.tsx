'use client';

import React, { useState, useRef, useEffect } from 'react';
import { HelpCircle } from 'lucide-react';

// Issue #136: this app relies on 62 native `title="..."` tooltips (sort
// column hints, metric explainers) to teach jargon like "RAPM" or
// "Ensemble Wins" — but native title tooltips only fire on :hover, so they
// never work on a touchscreen at all. GlossaryTerm replaces a tooltip with a
// tap-to-open popover that works identically on mouse and touch, derived
// from the same explanatory text that used to live in `title` attributes.

export interface GlossaryDefinition {
  term: string;
  definition: string;
}

// Term list derived from this app's existing `title="..."` tooltip text
// (StandingsClient.tsx sort-header hints, PlayoffSeriesClient.tsx /
// Sidebar.tsx metric explainers, PlayerDnaClient.tsx dossier labels).
export const GLOSSARY: Record<string, GlossaryDefinition> = {
  ensembleWins: {
    term: 'Ensemble Wins',
    definition:
      'Mean projected regular-season win total, averaged across all 4 model variants (RAPM, Bottom-Up, Fatigue, Ensemble) over 1,000 simulated seasons.',
  },
  percentileRange: {
    term: 'Percentile Range (p10-p90)',
    definition:
      "The gap between a team's 10th- and 90th-percentile simulated win totals — a wider range means a less predictable season.",
  },
  playoffProb: {
    term: 'Playoff Probability',
    definition: 'Share of the 1,000 simulated seasons in which this team finishes in a playoff position.',
  },
  titleProb: {
    term: 'Title Probability',
    definition: 'Share of the 1,000 simulated seasons in which this team wins the championship.',
  },
  rapm: {
    term: 'RAPM',
    definition:
      "Regularized Adjusted Plus-Minus — a ridge-regression estimate of a player's point impact per 100 possessions, adjusting for teammates and opponents on the floor.",
  },
  marginSigma: {
    term: 'Margin σ',
    definition:
      'Standard deviation of single-game score differentials around the expected margin. Turns an expected margin into a win probability via the normal CDF.',
  },
  netRatingMargin: {
    term: 'Net Rating Margin',
    definition:
      'Raw playoff net-rating differential between the two teams, adjusted by tactical mismatch deltas (pace, matchup exploits) before home-court advantage is applied.',
  },
  sweepProb: {
    term: 'Sweep Probability',
    definition: 'Share of simulated series this matchup ends in the minimum number of games (a sweep).',
  },
  hca: {
    term: 'HCA (Home-Court Advantage)',
    definition: 'Fixed point bonus added to a team’s expected margin in games played on their home floor.',
  },
  cosineSimilarity: {
    term: 'Cosine Similarity',
    definition:
      "A 0-100% score measuring how closely two players' 12-dimensional skill vectors point in the same direction — higher means more stylistically similar, independent of overall skill level.",
  },
  brierScore: {
    term: 'Brier Score',
    definition:
      'Mean squared error between a predicted win probability and the actual 0/1 outcome, averaged over every resolved game. 0 is a perfect forecaster; 0.25 is what guessing 50/50 every time scores.',
  },
  logLoss: {
    term: 'Log-Loss',
    definition:
      'Cross-entropy loss between predicted win probabilities and actual outcomes. Unlike Brier Score it penalizes confident-and-wrong predictions much more heavily — lower is better.',
  },
  precision: {
    term: 'Precision',
    definition:
      'Among games where the home team was forecast to win, the share the home team actually won. Higher precision means fewer false alarms when forecasting the home side.',
  },
  recall: {
    term: 'Recall',
    definition:
      'Also called sensitivity: among games the home team actually won, the share the model forecast the home team to win.',
  },
  specificity: {
    term: 'Specificity',
    definition:
      'Also called selectivity: among games the away team actually won, the share the model forecast the away team to win.',
  },
  F1: {
    term: 'F1',
    definition:
      'The harmonic mean of precision and recall for home-win forecasts, balancing false home-win forecasts against missed home wins on a 0 to 100% scale.',
  },
  'confusion matrix': {
    term: 'Confusion Matrix',
    definition:
      'A 2x2 table comparing what the model forecast (home team vs. away team) against what actually happened on the court, separating outcomes into true positives, false positives, false negatives, and true negatives.',
  },
  production: {
    term: 'production',
    definition:
      'The forecast the site publishes before games start. Other rows in a variant comparison are graded against the exact same games.',
  },
  'research backtest': {
    term: 'research backtest',
    definition:
      'A model tested after the fact on past games, never published before those games were played. Useful for comparison, but it is not a live track record.',
  },
  'component signal': {
    term: 'component signal',
    definition:
      'One piece of the production forecast graded on its own, such as a single rating component combined with home court and schedule without the rest of the blend. It ran on the same pre-game information as production.',
  },
  'Wilson interval': {
    term: 'Wilson interval',
    definition:
      'A 95% range for the true accuracy given the number of games graded. Wide ranges mean few games; two models whose ranges overlap may not truly differ.',
  },
  'same games': {
    term: 'same games',
    definition:
      'Every row in a variant comparison is graded on exactly the games the production row is graded on, so the accuracies can be compared directly.',
  },
};

export type GlossaryKey = keyof typeof GLOSSARY;

interface GlossaryTermProps {
  termKey?: GlossaryKey;
  term?: GlossaryKey | string;
  label?: string;
  className?: string;
}

export const GlossaryTerm: React.FC<GlossaryTermProps> = ({
  termKey,
  term,
  label,
  className = '',
}) => {
  const [isOpen, setIsOpen] = useState(false);
  const containerRef = useRef<HTMLSpanElement>(null);
  const lookup = termKey ?? term ?? '';
  const entry = GLOSSARY[lookup] ?? GLOSSARY[lookup.toLowerCase()];

  useEffect(() => {
    if (!isOpen) return;
    const handleOutside = (e: MouseEvent | TouchEvent) => {
      if (containerRef.current && !containerRef.current.contains(e.target as Node)) {
        setIsOpen(false);
      }
    };
    const handleEscape = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setIsOpen(false);
    };
    document.addEventListener('click', handleOutside);
    document.addEventListener('touchstart', handleOutside);
    document.addEventListener('keydown', handleEscape);
    return () => {
      document.removeEventListener('click', handleOutside);
      document.removeEventListener('touchstart', handleOutside);
      document.removeEventListener('keydown', handleEscape);
    };
  }, [isOpen]);

  if (!entry) {
    if (label || term) {
      return <span className={className}>{label ?? term}</span>;
    }
    return null;
  }

  const displayLabel = label ?? entry.term;

  return (
    <span ref={containerRef} className={`relative inline-flex items-center ${className}`}>
      <button
        type="button"
        onClick={(e) => {
          e.stopPropagation();
          setIsOpen((v) => !v);
        }}
        aria-expanded={isOpen}
        aria-label={`What does ${displayLabel} mean?`}
        className="touch-manipulation cursor-pointer inline-flex items-center gap-0.5 min-h-[24px] min-w-[24px] border-b border-dotted border-slate-500 hover:border-indigo-400 hover:text-indigo-300 transition-colors"
      >
        <span>{displayLabel}</span>
        <HelpCircle className="w-3 h-3 text-slate-400" />
      </button>

      {isOpen && (
        <div
          role="tooltip"
          className="absolute left-0 top-full mt-1.5 z-50 w-64 max-w-[85vw] bg-surface-raised border border-slate-700 rounded-lg p-3 shadow-2xl text-left"
        >
          <p className="text-[0.6875rem] sm:text-[0.625rem] font-bold text-indigo-400 uppercase tracking-wider mb-1">
            {displayLabel}
          </p>
          <p className="text-xs text-slate-300 leading-relaxed">{entry.definition}</p>
        </div>
      )}
    </span>
  );
};
