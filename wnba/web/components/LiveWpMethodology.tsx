import React from 'react';
import type { LiveWpValidation } from '@/lib/liveWpValidation';

/**
 * Methodology for the in-game win probability (front-office#401): the shared live formula with
 * WNBA settings, and its held-out validation from live_wp_validation.json. No file, no numbers.
 */
const f4 = (x: number) => x.toFixed(4);
const pct = (x: number) => `${(100 * x).toFixed(1)}%`;
const n = (x: number) => x.toLocaleString('en-US');
/** "(0.1,0.2]" -> "10–20%"; anything else is shown as written. */
export const binLabel = (bin: string) => {
  const m = /^[[(]([\d.]+),([\d.]+)[\])]$/.exec(bin);
  return m ? `${Math.round(100 * Number(m[1]))}–${Math.round(100 * Number(m[2]))}%` : bin;
};

export function LiveWpMethodology({ v }: { v: LiveWpValidation | null }) {
  return (
    <>
      <p>
        The win-probability curve for each game, and the live figure on game cards, use the same formula as the
        other sports on this site, with WNBA settings: P(home win) = Φ((lead + a + m·f) / (σ·√f)). Here f is the
        share of the 40-minute regulation still to play (four 10-minute quarters; in overtime, the 5-minute
        period&apos;s clock over 40 minutes), m is the pre-game expected home margin from the site&apos;s WNBA team
        ratings with the home edge included, a is half a possession&apos;s value to the team with the ball, and σ is
        the standard deviation of final margins. Before tip-off it equals the pre-game probability shown on Matchups. If an input
        is missing, no figure is shown.
      </p>
      {!v ? (
        <p>The validation numbers are not available right now.</p>
      ) : (
        <>
          <p>
            Settings were fitted on the {v.training_seasons[0]}–{v.training_seasons[v.training_seasons.length - 1]}{' '}
            seasons. The home edge fits at {v.settings.home_edge_fitted.toFixed(2)} points (standard error{' '}
            {v.settings.home_edge_fitted_se.toFixed(2)}, {n(v.settings.home_edge_games)} games; the 2020 bubble season is
            left out), so the site keeps {v.settings.home_edge_points.toFixed(2)}. σ is {v.settings.margin_sigma} points,
            the same as the pre-game model (the best in-game fit was {v.settings.margin_sigma_fitted}, a negligible
            difference). A possession is worth {v.settings.points_per_possession} points and{' '}
            {pct(v.settings.offensive_rebound_rate)} of rebounds after a miss are offensive.
          </p>
          <p>
            Checked on {v.holdout_seasons.join(' and ')}, seasons the fit never saw: {n(v.holdout.games)} games and{' '}
            {n(v.holdout.moments)} in-game moments, each scored against the final result. The baseline holds the
            pre-game probability for the whole game. In the back-test, teams are rated by their average margin over
            recent games before tip-off, because published ratings for a finished season already know its results.
          </p>
          <div className="overflow-x-auto">
            <table className="text-xs tabular-nums">
              <caption className="sr-only">Held-out accuracy of the in-game win probability</caption>
              <thead>
                <tr className="text-slate-300">
                  <th scope="col" className="pr-4 text-left font-medium" />
                  <th scope="col" className="pr-4 text-right font-medium">In-game model</th>
                  <th scope="col" className="pr-4 text-right font-medium">Pre-game only</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <th scope="row" className="pr-4 text-left font-normal">Brier score (lower is better)</th>
                  <td className="pr-4 text-right">{f4(v.holdout.brier.live)}</td>
                  <td className="pr-4 text-right">{f4(v.holdout.brier.pregame)}</td>
                </tr>
                <tr>
                  <th scope="row" className="pr-4 text-left font-normal">Log loss</th>
                  <td className="pr-4 text-right">{f4(v.holdout.log_loss.live)}</td>
                  <td className="pr-4 text-right">{f4(v.holdout.log_loss.pregame)}</td>
                </tr>
                {Object.entries(v.holdout.by_quarter).map(([q, b]) => (
                  <tr key={q}>
                    <th scope="row" className="pr-4 text-left font-normal">
                      Brier, {q} ({n(b.n)} moments)
                    </th>
                    <td className="pr-4 text-right">{f4(b.brier_live)}</td>
                    <td className="pr-4 text-right">{f4(b.brier_pregame)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p>
            The Brier gain over pre-game only is {f4(v.holdout.brier.pregame - v.holdout.brier.live)} (95% interval{' '}
            {f4(v.holdout.brier_gain_ci95[0])} to {f4(v.holdout.brier_gain_ci95[1])}, treating each game as one unit). Calibration:
            when the model says X%, the home team won within {(100 * v.holdout.calibration_mean_abs_gap).toFixed(1)} points
            of X on average. Like the NBA model, it is too sure of itself at the ends.
          </p>
          <div className="overflow-x-auto">
            <table className="text-xs tabular-nums">
              <caption className="sr-only">Calibration of the in-game win probability on held-out seasons</caption>
              <thead>
                <tr className="text-slate-300">
                  <th scope="col" className="pr-4 text-left font-medium">Predicted</th>
                  <th scope="col" className="pr-4 text-right font-medium">Moments</th>
                  <th scope="col" className="pr-4 text-right font-medium">Mean predicted</th>
                  <th scope="col" className="pr-4 text-right font-medium">Home won</th>
                </tr>
              </thead>
              <tbody>
                {v.holdout.calibration.map((b) => (
                  <tr key={b.bin}>
                    <th scope="row" className="pr-4 text-left font-normal">{binLabel(b.bin)}</th>
                    <td className="pr-4 text-right">{n(b.n)}</td>
                    <td className="pr-4 text-right">{b.mean_predicted == null ? '–' : pct(b.mean_predicted)}</td>
                    <td className="pr-4 text-right">{b.observed == null ? '–' : pct(b.observed)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}
    </>
  );
}
