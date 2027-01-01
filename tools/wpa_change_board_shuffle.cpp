// The shuffle counts of cb_shuffle_p() (R/change_board.R) for several runs of one player at once.
// Same random numbers in the same order, same subsets (row + u, ties by position), same tie band.
// Every denominator must be above 0 (minutes are), so the no-rate branch of cb_shuffle_p() is not needed.
#include <Rcpp.h>
#include <algorithm>
#include <cmath>
// [[Rcpp::export]]
Rcpp::IntegerVector wcb_hits(Rcpp::NumericMatrix num, Rcpp::NumericMatrix den, int n, int B, int chunk,
                             Rcpp::NumericVector obs, Rcpp::NumericVector tol) {
  const int g = num.nrow(), R = num.ncol();
  std::vector<double> X(R, 0.0), M(R, 0.0), u((size_t)chunk * g);
  for (int r = 0; r < R; r++) for (int i = 0; i < g; i++) { X[r] += num(i, r); M[r] += den(i, r); }
  Rcpp::IntegerVector hits(R);
  std::vector<std::pair<double, int> > key(g);
  int done = 0;
  while (done < B) {
    const int k = std::min(chunk, B - done);
    for (size_t j = 0; j < (size_t)k * g; j++) u[j] = unif_rand();
    for (int row = 0; row < k; row++) {
      for (int i = 0; i < g; i++) key[i] = std::make_pair((double)(row + 1) + u[row + (size_t)k * i], i);
      std::nth_element(key.begin(), key.begin() + n, key.end());
      for (int r = 0; r < R; r++) {
        double sx = 0, sm = 0;
        for (int j = 0; j < n; j++) { sx += num(key[j].second, r); sm += den(key[j].second, r); }
        if (std::fabs(sx / sm - (X[r] - sx) / (M[r] - sm)) >= obs[r] - tol[r]) hits[r]++;
      }
    }
    done += k;
  }
  return hits;
}
