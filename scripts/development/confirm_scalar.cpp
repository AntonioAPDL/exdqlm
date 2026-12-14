// Validation-only solver for a median AL model with baseline scale 0.5,
// a single intercept with N(0,4) prior, no regressors or free scale.
// Input columns are independent weight vectors on ascending y. The code
// implements the scalar fixed point without calling package routines.
#include <Rcpp.h>
#include <cmath>
#include <algorithm>

// [[Rcpp::export]]
Rcpp::NumericMatrix scalar_al_refits(Rcpp::NumericVector y,
                                     Rcpp::NumericMatrix weights) {
    const int n = y.size(), B = weights.ncol();
    if (n < 1 || weights.nrow() != n || B < 1)
        Rcpp::stop("Expected positive dimensions and one weight per observation");
    const double *x = y.begin();
    for (int i = 0; i < n; ++i)
        if (!std::isfinite(x[i]) || (i && x[i] < x[i-1]))
            Rcpp::stop("Expected sorted finite observations");
    Rcpp::NumericMatrix out(B, 4);
    for (int j = 0; j < B; ++j) {
        if (j % 128 == 0) Rcpp::checkUserInterrupt();
        const double *w = weights.begin() + j * n;
        double mass = 0.0;
        for (int i = 0; i < n; ++i) {
            if (!std::isfinite(w[i]) || w[i] <= 0)
                Rcpp::stop("Expected positive, finite masses");
            mass += w[i];
        }
        if (std::abs(mass - n) > 1e-9 * n)
            Rcpp::stop("Sum of masses must be n");
        int k = 0;
        double partial = w[0];
        while (k < n-1 && partial < 0.5 * mass) partial += w[++k];
        out(j, 0) = x[k];

        // E[1/v_i] = 4/sqrt((y_i-m)^2 + V). At sigma = 0.5, tau = 0.5,
        // B sigma = 4 and the regression precision contribution is w_i/d_i.
        // Start at the weighted median, independently of package starts.
        double m = x[k], V = 1.0/n;
        int iter;
        for (iter = 1; iter <= 5000; ++iter) {
            double P = 0.25, h = 0.0;
            for (int i = 0; i < n; ++i) {
                const double d = x[i] - m;
                const double u = w[i]/std::sqrt(d*d+V);
                P += u;
                h += x[i]*u;
            }
            const double next_m = h/P, next_V = 1/P;
            if (!std::isfinite(next_m) || !(next_V > 0.0))
                Rcpp::stop("Nonfinite scalar update");
            const bool stable = std::abs(next_m-m) < 1e-11 &&
                                std::abs(next_V-V) < 1e-12;
            m = next_m;
            V = next_V;
            if (stable) break;
        }
        if (iter > 5000) Rcpp::stop("Scalar solver stalled at column %d", j+1);
        out(j, 1) = m;
        out(j, 2) = V;
        out(j, 3) = iter;
    }
    Rcpp::colnames(out) = Rcpp::CharacterVector::create(
        "median", "mean", "variance", "iter");
    return out;
}
