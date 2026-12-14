#include <RcppArmadillo.h>
#include <boost/math/special_functions/erf.hpp>
#include <boost/math/distributions/normal.hpp>
#include <boost/math/special_functions/bessel.hpp>
#include <cmath>
#include <algorithm>  

// [[Rcpp::depends(RcppArmadillo)]]
// [[Rcpp::depends(BH)]]

using namespace Rcpp;
using namespace arma;

double psi(double x, double alpha, double lambda) {
    return -2.0 * alpha * std::pow(sinh(x / 2.0), 2) - lambda * (std::expm1(x) - x);
}

double dpsi(double x, double alpha, double lambda) {
    return -alpha * sinh(x) - lambda * std::expm1(x);
}

double g(double x, double sd, double td, double f1, double f2) {
    if (x >= -sd && x <= td) {
        return 1.0;
    } else if (x > td) {
        return f1;
    } else if (x < -sd) {
        return f2;
    }
    return 0.0; // This should not happen
}

double sample_gig_devroye(double p, double a, double b) {
    // Exact one-sided limit. Never replace a valid small parameter by a floor.
    if (b == 0.0 && p > 0.0 && std::isfinite(p) && a > 0.0 && std::isfinite(a))
        return R::rgamma(p, 2.0 / a);
    if (!std::isfinite(p) || !std::isfinite(a) || !std::isfinite(b) || a <= 0.0 || b <= 0.0) {
        return NA_REAL;
    }
    // Devroye's envelope uses nonnegative order. For negative order
    // draw the reciprocal with exchanged scale parameters.
    const double lambda = std::abs(p);
    const double omega = sqrt(a) * sqrt(b);
    if (!std::isfinite(omega) || omega <= 0.0) {
        return NA_REAL;
    }
    const double radius = std::hypot(omega, lambda);
    const double alpha = omega * (omega / (radius + lambda));
    if (!std::isfinite(alpha) || alpha <= 0.0) {
        return NA_REAL;
    }
    double t, s;

    // Find t
    double x = -psi(1.0, alpha, lambda);
    if (x >= 0.5 && x <= 2.0) {
        t = 1.0;
    } else if (x > 2.0) {
        t = sqrt(2.0 / (alpha + lambda));
    } else {
        t = log(4.0 / (alpha + 2.0 * lambda));
    }

    // Find s
    x = -psi(-1.0, alpha, lambda);
    if (x >= 0.5 && x <= 2.0) {
        s = 1.0;
    } else if (x > 2.0) {
        s = sqrt(4.0 / (alpha * cosh(1.0) + lambda));
    } else {
        s = std::min(1.0 / lambda, std::acosh(1.0 + 1.0 / alpha));
    }

    double eta = -psi(t, alpha, lambda);
    double zeta = -dpsi(t, alpha, lambda);
    double theta = -psi(-s, alpha, lambda);
    double xi = dpsi(-s, alpha, lambda);

    double p_const = 1.0 / xi;
    double r = 1.0 / zeta;
    double td = t - r * eta;
    double sd = s - p_const * theta;
    double q = td + sd;

    double X, U, V, W;
    bool done = false;
    int guard = 0;
    while (!done) {
        U = R::runif(0.0, 1.0);
        V = R::runif(0.0, 1.0);
        W = R::runif(0.0, 1.0);
        if (U < q / (p_const + q + r)) {
            X = -sd + q * V;
        } else if (U < (q + r) / (p_const + q + r)) {
            X = td - r * log(V);
        } else {
            X = -sd + p_const * log(V);
        }

        const double top = X > td ? -eta - zeta * (X - t) :
                           X < -sd ? -theta + xi * (X + s) : 0.0;
        const double target = psi(X, alpha, lambda);
        if (!std::isfinite(top) || std::isnan(target)) return NA_REAL;
        done = log(W) + top <= target;
        if (++guard > 10000000) {
            return NA_REAL;
        }
    }

    const double out = p < 0 ? exp(-X) * (b / (lambda + radius))
                             : exp(X) * ((lambda + radius) / a);
    if (!std::isfinite(out) || out <= 0.0) {
        return NA_REAL;
    }
    return out;
}

// [[Rcpp::export]]
Rcpp::NumericMatrix sample_gig_devroye_vector(int n_samples, double p, double a,
                                              Rcpp::NumericVector b_vec) {
    int TT = b_vec.size();
    Rcpp::NumericMatrix samples(n_samples, TT);

    if (!std::isfinite(p) || !std::isfinite(a) || a <= 0.0) {
        Rcpp::stop("sample_gig_devroye_vector: p and a must be finite, and a must be > 0");
    }
    int bad_idx = -1;
    double bad_val = NA_REAL;
    for (int t = 0; t < TT; ++t) {
        if (!std::isfinite(b_vec[t]) || b_vec[t] < 0.0 || (b_vec[t] == 0.0 && p <= 0.0)) {
            bad_idx = t;
            bad_val = b_vec[t];
            break;
        }
    }
    if (bad_idx >= 0) {
        Rcpp::stop("sample_gig_devroye_vector: b_vec must be finite, nonnegative and positive for nonpositive order (first bad index=%d, value=%g)", bad_idx + 1, bad_val);
    }

    for (int t = 0; t < TT; ++t) {
        for (int i = 0; i < n_samples; ++i) {
            samples(i, t) = sample_gig_devroye(p, a, b_vec[t]);
        }
    }

    return samples;
}

// [[Rcpp::export]]
Rcpp::NumericMatrix sample_gig_devroye_pairs(int n_samples, double p,
                                             Rcpp::NumericVector a_vec,
                                             Rcpp::NumericVector b_vec) {
    int TT = b_vec.size();
    Rcpp::NumericMatrix samples(n_samples, TT);

    if (!std::isfinite(p)) {
        Rcpp::stop("sample_gig_devroye_pairs: p must be finite");
    }
    if (a_vec.size() != TT) {
        Rcpp::stop("sample_gig_devroye_pairs: a_vec and b_vec must have the same length");
    }

    int bad_a_idx = -1;
    double bad_a_val = NA_REAL;
    for (int t = 0; t < TT; ++t) {
        if (!std::isfinite(a_vec[t]) || a_vec[t] <= 0.0) {
            bad_a_idx = t;
            bad_a_val = a_vec[t];
            break;
        }
    }
    if (bad_a_idx >= 0) {
        Rcpp::stop("sample_gig_devroye_pairs: a_vec must be finite and > 0 (first bad index=%d, value=%g)", bad_a_idx + 1, bad_a_val);
    }

    int bad_b_idx = -1;
    double bad_b_val = NA_REAL;
    for (int t = 0; t < TT; ++t) {
        if (!std::isfinite(b_vec[t]) || b_vec[t] < 0.0 || (b_vec[t] == 0.0 && p <= 0.0)) {
            bad_b_idx = t;
            bad_b_val = b_vec[t];
            break;
        }
    }
    if (bad_b_idx >= 0) {
        Rcpp::stop("sample_gig_devroye_pairs: b_vec must be finite, nonnegative and positive for nonpositive order (first bad index=%d, value=%g)", bad_b_idx + 1, bad_b_val);
    }

    for (int t = 0; t < TT; ++t) {
        for (int i = 0; i < n_samples; ++i) {
            samples(i, t) = sample_gig_devroye(p, a_vec[t], b_vec[t]);
        }
    }

    return samples;
}

double rasym_laplace(double mu, double sigma, double tau) {
    double U = R::runif(0.0, 1.0);
    if (U < tau) {
        return mu + sigma / (1-tau) * std::log(1/tau*U);
    } else {
        return mu - sigma / tau * std::log(1/(1-tau)*(1 - U));
    }
}

double log_g(double gam) {
    boost::math::normal_distribution<> normal_dist;
    double cdf_val = cdf(normal_dist, -std::abs(gam));
    return std::log(2) + std::log(cdf_val) + 0.5 * gam * gam;
}

double p_fn(double p0, double gam) {
    double log_g_val = log_g(gam);
    return (p0 - (gam < 0)) / std::exp(log_g_val) + (gam < 0);
}

double A_fn(double p0, double gam) {
    double temp_p = p_fn(p0, gam);
    return (1 - 2 * temp_p) / (temp_p * (1 - temp_p));
}

double B_fn(double p0, double gam) {
    double temp_p = p_fn(p0, gam);
    return 2 / (temp_p * (1 - temp_p));
}

double C_fn(double p0, double gam) {
    double temp_p = p_fn(p0, gam);
    return 1 / ((gam > 0) - temp_p);
}

// [[Rcpp::export]]
arma::cube sample_multivariate_normal(int n_samp, int TT, arma::cube sC,
                                      arma::mat sm, int p, int J) {
    arma::cube samp_theta(p + J, TT, n_samp, arma::fill::zeros);

    for (int t = 0; t < TT; ++t) {
        arma::mat LL = arma::trans(chol(sC.slice(t)));
        for (int i = 0; i < n_samp; ++i) {
            arma::vec z(p + J, arma::fill::zeros);
            for (int j = 0; j < p + J; ++j) z[j] = R::rnorm(0.0, 1.0);
            samp_theta.slice(i).col(t) = sm.col(t) + LL * z;
        }
    }

    return samp_theta;
}

// Compiled posterior predictive sampler.
// [[Rcpp::export]]
arma::cube samp_post_pred(int n_samp, int TT, int p, int J, arma::cube samp_theta,
                          arma::cube FF, arma::mat samp_sigma, double p0,
                          arma::mat samp_gamma, arma::cube samp_sts) {

    arma::cube out(J + 1, TT, n_samp, arma::fill::zeros);

    for (int j = 0; j <= J; ++j) {
        for (int t = 0; t < TT; ++t) {
            arma::vec FF_jt = FF.slice(t).col(j);
            for (int i = 0; i < n_samp; ++i) {
                arma::vec theta_jt = samp_theta.slice(i).col(t);
                double xb  = arma::dot(FF_jt, theta_jt);
                double pf  = p_fn(p0, samp_gamma(j, i));
                double Cf  = C_fn(p0, samp_gamma(j, i));
                double val = xb + Cf * std::abs(samp_gamma(j, i)) *
                             samp_sts(j, t, i) * samp_sigma(j, i)
                           + samp_sigma(j, i) * rasym_laplace(0, 1, pf);
                out(j, t, i) = val;
            }
        }
    }

    return out;
}

// Compiled posterior draw and posterior predictive sampler.
// [[Rcpp::export]]
Rcpp::List generate_samples(int n_samp, int TT, int p, int J, arma::cube FF, arma::cube sC, arma::mat sm, 
                            arma::mat samp_sigma, double p0, arma::mat samp_gamma, arma::cube samp_sts) {
    
    arma::cube samp_theta = sample_multivariate_normal(n_samp, TT, sC, sm, p, J);
    arma::cube samp_post_pred_result = samp_post_pred(n_samp, TT, p, J, samp_theta, FF, samp_sigma, p0, samp_gamma, samp_sts);
    
    return Rcpp::List::create(Rcpp::Named("samp_theta") = samp_theta, Rcpp::Named("samp_post_pred") = samp_post_pred_result);
}


// New samp_post_pred_synth function
// [[Rcpp::export]]
Rcpp::List samp_post_pred_synth(int n_samp, int k_forecast, int p_ens, int J,
                                arma::cube samp_theta_ens, arma::cube FF_ens,
                                arma::mat samp_sigma, double p0,
                                arma::mat samp_gamma, Rcpp::List samp_sts_ens) {
    Rcpp::List out(J);

    for (int j = 0; j < J; ++j) {
        arma::cube sts = Rcpp::as<arma::cube>(samp_sts_ens[j]);
        int K = sts.n_cols;
        arma::cube res(k_forecast, K, n_samp, arma::fill::zeros);

        for (int k = 0; k < K; ++k) {
            for (int t = 0; t < k_forecast; ++t) {
                arma::vec FF_jt = FF_ens.slice(t).col(j);
                for (int i = 0; i < n_samp; ++i) {
                    arma::vec theta_jt = samp_theta_ens.slice(i).col(t);
                    double xb  = arma::dot(FF_jt, theta_jt);
                    double pf  = p_fn(p0, samp_gamma(j, i));
                    double Cf  = C_fn(p0, samp_gamma(j, i));
                    res(t, k, i) = xb + Cf * std::abs(samp_gamma(j, i)) *
                                   sts(k, t, i) * samp_sigma(j, i)
                                 + samp_sigma(j, i) * rasym_laplace(0, 1, pf);
                }
            }
        }
        out[j] = res;
    }

    return out;
}

// Modify the generate_synth_samples function to use samp_post_pred_synth
// [[Rcpp::export]]
Rcpp::List generate_synth_samples(int n_samp, int TT, int p, int J, arma::cube FF, arma::cube sC, arma::mat sm, 
                                  arma::mat samp_sigma, double p0, arma::mat samp_gamma, arma::cube samp_sts,
                                  Rcpp::List samp_sts_ens, int k_forecast, int p_ens, arma::cube FF_ens, 
                                  arma::cube sC_ens, arma::mat sm_ens) {
    
    arma::cube samp_theta = sample_multivariate_normal(n_samp, TT, sC, sm, p, J);
    arma::cube samp_theta_ens = sample_multivariate_normal(n_samp, k_forecast, sC_ens, sm_ens, p_ens, J);

    // arma::cube samp_post_pred_result = samp_post_pred(n_samp, TT, p, J, samp_theta, FF, samp_sigma, p0, samp_gamma, samp_sts);
    // Rcpp::List samp_post_pred_result_ens = samp_post_pred_synth(n_samp, k_forecast, p_ens, J, samp_theta_ens, FF_ens, samp_sigma, p0, samp_gamma, samp_sts_ens);
        
    return Rcpp::List::create(Rcpp::Named("samp_theta") = samp_theta, 
                              Rcpp::Named("samp_theta_ens") = samp_theta_ens); 
                            //   Rcpp::Named("samp_post_pred") = samp_post_pred_result,
                            //   Rcpp::Named("samp_post_pred_ens") = samp_post_pred_result_ens);
}

// [[Rcpp::export]]
Rcpp::List generate_synth_samples_retro_part(int n_samp, int TT, int p, int J, arma::cube sC, arma::mat sm) {
    arma::cube samp_theta = sample_multivariate_normal(n_samp, TT, sC, sm, p, J);
    return Rcpp::List::create(Rcpp::Named("samp_theta") = samp_theta); 
}


// [[Rcpp::export]]
Rcpp::List generate_synth_samples_forecast_part(int n_samp, int J, int k_forecast, int p_ens, 
                                  arma::cube sC_ens, arma::mat sm_ens) {
    arma::cube samp_theta_ens = sample_multivariate_normal(n_samp, k_forecast, sC_ens, sm_ens, p_ens, J);
    return Rcpp::List::create(Rcpp::Named("samp_theta_ens") = samp_theta_ens); 
}


// Remove or comment out unused variable in samp_post_pred_extended function
// [[Rcpp::export]]
arma::cube samp_post_pred_extended(int n_samp, int TT, int p, int J,
                                   arma::cube samp_theta, arma::cube FF,
                                   arma::mat samp_sigma, double p0,
                                   arma::mat samp_gamma, arma::cube samp_sts,
                                   arma::cube samp_uts) {
    arma::cube out(J + 1, TT, n_samp, arma::fill::zeros);

    for (int j = 0; j <= J; ++j) {
        for (int t = 0; t < TT; ++t) {
            arma::vec FF_jt = FF.slice(t).col(j);
            for (int i = 0; i < n_samp; ++i) {
                arma::vec theta_jt = samp_theta.slice(i).col(t);

                double xb = arma::dot(FF_jt, theta_jt);
                double Af = A_fn(p0, samp_gamma(j, i));
                double Bf = B_fn(p0, samp_gamma(j, i));
                double Cf = C_fn(p0, samp_gamma(j, i));

                double loc = xb + Cf * std::abs(samp_gamma(j, i))
                                  * samp_sts(j, t, i) * samp_sigma(j, i)
                            + Af * samp_uts(j, t, i);

                double sd  = std::sqrt(samp_sigma(j, i) * Bf * samp_uts(j, t, i));
                out(j, t, i) = loc + sd * R::rnorm(0.0, 1.0);
            }
        }
    }

    return out;
}

// Compiled extended posterior draw and posterior predictive sampler.
// [[Rcpp::export]]
Rcpp::List generate_samples_ext(int n_samp, int TT, int p, int J, arma::cube FF, arma::cube sC, arma::mat sm, 
                            arma::mat samp_sigma, double p0, arma::mat samp_gamma, arma::cube samp_sts, arma::cube samp_uts) {
    
    arma::cube samp_theta = sample_multivariate_normal(n_samp, TT, sC, sm, p, J);
    arma::cube samp_post_pred_result = samp_post_pred_extended(n_samp, TT, p, J, samp_theta, FF, samp_sigma, p0, samp_gamma, samp_sts, samp_uts);
    
    return Rcpp::List::create(Rcpp::Named("samp_theta") = samp_theta, Rcpp::Named("samp_post_pred") = samp_post_pred_result);
}

// [[Rcpp::export]]
arma::cube DISC_sample_multivariate_normal(int n_samp, int TT,
                                           arma::cube sC, arma::mat sm, int n) {
    arma::cube out(n, TT, n_samp, arma::fill::zeros);

    for (int t = 0; t < TT; ++t) {
        arma::mat LL = arma::trans(chol(sC.slice(t)));
        for (int i = 0; i < n_samp; ++i) {
            arma::vec z(n, arma::fill::zeros);
            for (int j = 0; j < n; ++j) z[j] = R::rnorm(0.0, 1.0);
            out.slice(i).col(t) = sm.col(t) + LL * z;
        }
    }

    return out;
}


// [[Rcpp::export]]
Rcpp::List DISC_generate_synth_samples_retro_part(int n_samp, int TT, int n, arma::cube sC, arma::mat sm) {
    arma::cube samp_theta = DISC_sample_multivariate_normal(n_samp, TT, sC, sm, n);
    return Rcpp::List::create(Rcpp::Named("samp_theta") = samp_theta); 
}
