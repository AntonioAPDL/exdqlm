// Gaussian state updates for varying observation scales.
// [[Rcpp::depends(RcppArmadillo)]]
#include <RcppArmadillo.h>
#include <limits>
#include <cmath>

namespace {
arma::mat sym(const arma::mat& A) {
    return 0.5 * (A + A.t());
}

// Principal symmetric square roots avoid sign and ordering choices in
// eigenvectors. Do not replace deterministic directions with added jitter.
arma::mat spectral(const arma::mat& A, bool inverse = false) {
    arma::vec d;
    arma::mat U;
    if (!A.is_finite() || !arma::eig_sym(d, U, sym(A)))
        Rcpp::stop("State covariance eigendecomposition failed");
    const double scale = arma::abs(d).max();
    if (d.min() < -1e-9 * scale)
        Rcpp::stop("Indefinite state covariance");
    const double cutoff = scale * d.n_elem * std::numeric_limits<double>::epsilon();
    for (double& x : d) {
        if (inverse) x = (x > cutoff) ? (1.0/x) : 0.0;
        else x = std::sqrt(std::max(0.0, x));
    }
    return sym(U * arma::diagmat(d) * U.t());
}
}

// [[Rcpp::export]]
Rcpp::List cpp_scale_state(Rcpp::List dyn, Rcpp::NumericVector z, Rcpp::NumericVector noise) {
    using arma::mat;
    using arma::vec;
    using arma::cube;
    using arma::uword;
    const Rcpp::List model = dyn["model"];
    vec prev = Rcpp::as<vec>(model["m0"]);
    mat V = Rcpp::as<mat>(model["C0"]);
    const mat F = Rcpp::as<mat>(dyn["F"]);
    const cube G = Rcpp::as<cube>(dyn["G"]);
    const Rcpp::LogicalVector obs = dyn["obs"];
    const uword p = F.n_rows, n = F.n_cols;
    if (!p || !n || G.n_rows!=p || G.n_cols!=p || G.n_slices!=n ||
        V.n_rows!=p || V.n_cols!=p || prev.n_elem!=p ||
        static_cast<uword>(obs.size())!=n || z.size()!=noise.size() ||
        !F.is_finite() || !G.is_finite() || !V.is_finite() || !prev.is_finite())
        Rcpp::stop("Invalid state dimensions or inputs");
    const bool fixed = dyn.containsElementNamed("Q") && !Rf_isNull(dyn["Q"]);
    mat discount;
    cube W(p,p,n);
    if (fixed) {
        W = Rcpp::as<cube>(dyn["Q"]);
        if (W.n_rows!=p || W.n_cols!=p || W.n_slices!=n || !W.is_finite())
            Rcpp::stop("Invalid fixed state innovations");
    } else {
        discount = Rcpp::as<mat>(dyn["D"]);
        if (discount.n_rows!=p || discount.n_cols!=p || !discount.is_finite())
            Rcpp::stop("Invalid discount matrix");
    }
    const mat I = arma::eye<mat>(p,p);
    mat m(p,n), a(p,n);
    cube C(p,p,n), R(p,p,n), root(p,p,n);
    cube J(p,p,n,arma::fill::zeros), lag(p,p,n,arma::fill::zeros);
    Rcpp::NumericVector errors(n, NA_REAL);
    double logZ = 0;
    R_xlen_t j = 0;
    for (uword i=0; i<n; ++i) {
        if ((i & 255u)==0u) Rcpp::checkUserInterrupt();
        if (obs[i]==NA_LOGICAL) Rcpp::stop("Invalid observation mask");
        const mat& g = G.slice(i);
        a.col(i) = g * prev;
        const mat P = sym(g * V * g.t());
        if (!fixed) W.slice(i) = discount % P;
        const mat& r = R.slice(i) = sym(P + W.slice(i));
        if (obs[i]) {
            if (j>=z.size() || !R_FINITE(z[j]) || !R_FINITE(noise[j]) || noise[j]<=0)
                Rcpp::stop("Invalid Gaussian observations or noise");
            const vec f = F.col(i);
            const vec h = r * f;
            const double s = arma::dot(h,f) + noise[j];
            if (!R_FINITE(s) || s<=0) Rcpp::stop("Nonpositive forecast variance");
            const double e = z[j] - arma::dot(a.col(i),f);
            errors[i] = e/std::sqrt(s);
            logZ += R::dnorm(e,0.0,std::sqrt(s),true);
            const vec K = h / s;
            prev = a.col(i) + K * e;
            // Joseph form retains variance when noise is much smaller than P.
            const mat A = I - K * f.t();
            V = sym(A * r * A.t() + noise[j] * K * K.t());
            ++j;
        } else {
            prev = a.col(i);
            V = r;
        }
        m.col(i) = prev;
        C.slice(i) = V;
    }
    if (j!=z.size()) Rcpp::stop("Observation count mismatch");
    mat sm = m;
    cube S = C;
    root.slice(n-1) = spectral(C.slice(n-1));
    for (uword it=n-1; it>0; --it) {
        if ((it & 255u)==0u) Rcpp::checkUserInterrupt();
        const uword i = it - 1;
        const mat& Ct = C.slice(i);
        const mat& g = G.slice(it);
        const mat B = Ct * g.t() * spectral(R.slice(it),true);
        J.slice(i) = B;
        sm.col(i) = m.col(i) + B * (sm.col(it) - a.col(it));
        lag.slice(i) = B * S.slice(it);
        const mat A = I - B * g;
        const mat cond = sym(A * Ct * A.t() + B * W.slice(it) * B.t());
        S.slice(i) = sym(cond + lag.slice(i) * B.t());
        root.slice(i) = spectral(cond);
    }
    Rcpp::NumericVector signal(j), variance(j);
    j = 0;
    for (uword i=0; i<n; ++i) {
        if (!obs[i]) continue;
        const vec f = F.col(i);
        signal[j] = arma::dot(f,sm.col(i));
        variance[j] = std::max(0.0,arma::dot(f,S.slice(i)*f));
        ++j;
    }
    if (!sm.is_finite() || !S.is_finite() || !R_FINITE(logZ))
        Rcpp::stop("Nonfinite smoother output");
    return Rcpp::List::create(Rcpp::Named("sm")=sm, Rcpp::Named("sC")=S,
        Rcpp::Named("fm")=m, Rcpp::Named("fC")=C, Rcpp::Named("lag")=lag,
        Rcpp::Named("J")=J, Rcpp::Named("root")=root,
        Rcpp::Named("standard.forecast.errors")=errors, Rcpp::Named("signal")=signal,
        Rcpp::Named("variance")=variance, Rcpp::Named("logZ")=logZ);
}

// [[Rcpp::export]]
arma::mat cpp_scale_path(const arma::mat& sm, const arma::cube& J, const arma::cube& root, const arma::mat& normals) {
    const arma::uword p=sm.n_rows, n=sm.n_cols;
    if (!p || !n || J.n_slices!=n || J.n_rows!=p || J.n_cols!=p ||
        root.n_slices!=n || root.n_rows!=p || root.n_cols!=p ||
        normals.n_rows!=p || normals.n_cols!=n || !normals.is_finite())
        Rcpp::stop("Invalid FFBS inputs");
    arma::mat path=sm;
    for (arma::uword it=n; it>0; --it) {
        if ((it & 255u)==0u) Rcpp::checkUserInterrupt();
        const arma::uword i=it-1;
        if (it<n) path.col(i) += J.slice(i)*(path.col(it)-sm.col(it));
        path.col(i) += root.slice(i)*normals.col(n-it);
    }
    if (!path.is_finite()) Rcpp::stop("Nonfinite FFBS path");
    return path;
}
