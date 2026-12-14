#include <Rcpp.h>
// [[Rcpp::depends(BH)]]
#include <sstream>
#include <cmath>
#include <limits>
#include <boost/math/tools/roots.hpp>  // Boost root-finding
#include <boost/math/distributions/normal.hpp>  // Boost for Phi function
#include <Rmath.h>

using namespace Rcpp;
using namespace boost::math;

// Constants for numerical stability
const double EPSILON = 1e-20;
const double INF = std::numeric_limits<double>::infinity();


// Normal CDF function (Phi) using Rcpp
inline double normal_cdf(double x) {
    return 0.5 * erfc(-x * M_SQRT1_2);
}

// log{2 exp(x^2/2) Phi(-x)}. Subtracting the two large terms
// directly loses precision in the implied AL rate at a shape boundary.
inline long double log_g_precise(long double x) {
    if (x < 1) return std::log1p(-std::erf(x/std::sqrt(2.L)))+x*x/2;
    if (x < 12) return std::log(std::erfc(x/std::sqrt(2.L)))+x*x/2;
    // Mills ratio expansion; at x >= 12 the next relative term is < 3e-18.
    const long double v = 1/(x*x);
    long double sum = 0;
    for (int j=17;j>=1;--j) sum = -(2*j-1)*v*(1+sum);
    return -0.2257913526447274323630976L - std::log(x) + std::log1p(sum);
}

inline double log_g_gamma(double gamma) {
    const double x = std::abs(gamma);
    if (x >= 12) return static_cast<double>(log_g_precise(x));
    return std::log(2.0)+R::pnorm5(-x,0.0,1.0,1,1)+0.5*x*x;
}

// Derivative of g_gamma
inline double g_gamma_prime(double gamma) {
    double phi_prime = std::exp(-0.5 * gamma * gamma) / std::sqrt(2.0 * M_PI);
    double phi_val = normal_cdf(-std::abs(gamma));
    return 2.0 * std::exp(0.5 * gamma * gamma) * (phi_prime - std::abs(gamma) * phi_val);
}

// Solve log(g_gamma(gamma)) = log(target) on gamma >= 0 using bisection.
struct LogGGammaRootFinder {
    double log_target;
    explicit LogGGammaRootFinder(double lt) : log_target(lt) {}

    double operator()(double gamma) const {
        return log_g_gamma(gamma) - log_target;
    }
};

double find_gamma_root_boost(double target) {
    using namespace boost::math::tools;
    if (target <= 0.0 || target >= 1.0) {
        std::ostringstream oss;
        oss << "Invalid target for gamma root: " << target << ".";
        Rcpp::stop(oss.str());
    }

    double log_target = std::log(target);
    double lower = 0.0;
    double upper = 1.0;

    // Expand the upper bracket until we cross the root.
    // log_g_gamma(gamma) is monotone decreasing for gamma >= 0.
    for (int i = 0; i < 200 && log_g_gamma(upper) > log_target; ++i) {
        upper *= 2.0;
    }
    if (!(log_g_gamma(upper) <= log_target)) {
        std::ostringstream oss;
        oss << "Unable to bracket gamma root for target=" << target << ".";
        Rcpp::stop(oss.str());
    }

    eps_tolerance<double> tol(1000);
    uintmax_t max_iter = 100000;
    std::pair<double, double> result =
        bisect(LogGGammaRootFinder(log_target), lower, upper, tol, max_iter);

    return (result.first + result.second) / 2.0;
}

void compute_gamma_bounds(double p0, double &L, double &U) {
    try {
        L = -find_gamma_root_boost(1.0 - p0);
        U = find_gamma_root_boost(p0);
    } catch (...) {
        std::ostringstream oss;
        oss << "Unable to determine valid gamma bounds for p0 = " << p0 << ".";
        Rcpp::stop(oss.str());
    }

    if (L >= U || L > 0.0 || U < 0.0) {
        std::ostringstream oss;
        oss << "Invalid gamma bounds: L=" << L << ", U=" << U << ", p0=" << p0 << ".";
        Rcpp::stop(oss.str());
    }
}



// [[Rcpp::export(name = "get_gamma_bounds_cpp")]]
NumericVector get_gamma_bounds(double p0) {
    if (!(p0>0 && p0<1)) {
        stop("Error: p0 must be in the range (0,1).");
    }

    double L, U;
    compute_gamma_bounds(p0, L, U);
    
    return NumericVector::create(Named("L") = L, Named("U") = U);
}

void validate_and_compute_parameters(double gamma, double p0, double &p, double &alpha) {
    if (!(p0>0 && p0<1)) {
        stop("Error: p0 must be in the range (0,1).");
    }

    double L, U;
    compute_gamma_bounds(p0, L, U);

    // Allow gamma = 0 explicitly
    if (gamma == 0.0) {
        p = p0;
        alpha = 0.0;
        return;
    }

    // Ensure gamma is in valid range
    if (!std::isfinite(gamma) || gamma <= L || gamma >= U) {
        std::ostringstream oss;
        oss << "gamma out of bounds: gamma=" << gamma << ", allowed=(" << L << ", " << U << ").";
        Rcpp::stop(oss.str());
    }

    // Compute p and alpha
    double g_val = std::exp(log_g_gamma(gamma));
    // Preserve ordinary-rate draws while resolving the small rate via
    // expm1 rather than subtracting nearly equal probabilities.
    const long double target = gamma < 0 ? 1.L-p0 : p0;
    if (std::abs(gamma) >= 12 || target > (1-1e-5)*g_val) {
        const long double lp = std::log(target)-log_g_precise(std::abs(gamma));
        const double small = static_cast<double>(-std::expm1(lp));
        p = gamma < 0 ? small : static_cast<double>(std::exp(lp));
        if (!(small>0 && p>0 && p<1)) stop("Shape too close to boundary");
        alpha = gamma / small;
        return;
    }
    p = (gamma < 0) + (p0 - (gamma < 0)) / g_val;
    if (!(p>0 && p<1)) stop("Shape too close to boundary");
    alpha = std::abs(gamma) / ((gamma > 0) - p);
}


// Positive half-normal shift after reflection. Work with scaled tails so
// the terms exp(b^2/2) Phi(-b) never overflow individually.
namespace {
double gal_scaled(double x) {
    if (x < 30) return R::pnorm(-x,0.,1.,true,true)+0.5*x*x;
    const double t = 1/(x*x);
    return -0.91893853320467274178 - std::log(x) +
        std::log1p(t*(-1+t*(3+t*(-15+t*(105+t*(-945+10395*t))))));
}

double gal_add(double a, double b) {
    if (a==-INF || b==-INF) return std::max(a,b);
    return std::max(a,b) + std::log1p(std::exp(-std::abs(a-b)));
}

double gal_complement(double a) {
    return a < -M_LN2 ? std::log1p(-std::exp(a)) : std::log(-std::expm1(a));
}

double gal_value(double z, double p, double h, bool lower, bool density, double shape) {
    if (std::isnan(z)) return z;
    if (!std::isfinite(z)) return density || ((z<0)==lower) ? -INF : 0;
    if (h<0) return gal_value(-z,1-p,-h,!lower,density,shape);
    const double q = h>0 && p>1-1e-5 ? std::abs(shape)/h : 1-p;
    if (h==0) {
        if (density) return std::log(p)+std::log(q)+(z<0 ? q : -p)*z;
        const double log_tail = z<=0 ? std::log(p)+q*z : std::log(q)-p*z;
        return (z<=0)==lower ? log_tail : gal_complement(log_tail);
    }
    const double d=q*h, b=p*h;
    if (z<=0) {
        const double left = M_LN2+std::log(p)+gal_scaled(d)+q*z;
        if (density) return left+std::log(q);
        return lower ? left : gal_complement(left);
    }
    const double w=z/h;
    // A and B are the half-normal integrals on either side of w.
    const double a=gal_scaled(w+d)-0.5*w*w;
    const double c=R::pnorm(w-b,0.,1.,true,true);
    const double v=w<=b ? gal_scaled(b-w)-0.5*w*w : 0.5*b*b-p*z+c;
    const double diff=w<=b ? gal_scaled(b)-p*z-v : R::pnorm(-b,0.,1.,true,true)-c;
    const double part=diff<0 ? v+gal_complement(diff) : -INF;
    if (density) return M_LN2+std::log(p)+std::log(q)+gal_add(a,part);
    // Survival = 2 [ Q(w) - p A + q B ].
    const double u=gal_scaled(w);
    const double remainder=std::isfinite(u) ?
        u+gal_complement(std::log(p)+gal_scaled(w+d)-u)-0.5*w*w : -INF;
    const double right=M_LN2+gal_add(remainder,std::log(q)+part);
    return lower ? gal_complement(right) : right;
}
}

// [[Rcpp::export(name = "dexal_cpp")]]
double dexal(double x, double p0 = 0.5, double mu = 0.0, double sigma = 1.0, double gamma = 0.0, bool log_ = false) {
    if (!(sigma>0) || !std::isfinite(sigma)) stop("Error: sigma must be strictly positive and finite.");
    double p, alpha;
    validate_and_compute_parameters(gamma,p0,p,alpha);
    const double l=gal_value((x-mu)/sigma,p,alpha,true,true,gamma)-std::log(sigma);
    return log_ ? l : std::exp(l);
}

// [[Rcpp::export(name = "pexal_cpp")]]
double pexal(double q, double p0 = 0.5, double mu = 0.0, double sigma = 1.0, double gamma = 0.0, bool lower_tail = true, bool log_p = false) {
    if (!(sigma>0) || !std::isfinite(sigma)) stop("Error: sigma must be strictly positive and finite.");
    double p, alpha;
    validate_and_compute_parameters(gamma,p0,p,alpha);
    const double l=gal_value((q-mu)/sigma,p,alpha,lower_tail,false,gamma);
    return log_p ? l : std::exp(l);
}

// [[Rcpp::export(name = "qexal_cpp")]]
double qexal(double prob, double p0 = 0.5, double mu = 0.0, double sigma = 1.0, double gamma = 0.0, bool lower_tail = true, bool log_p = false) {
    if (!(sigma>0) || !std::isfinite(sigma)) stop("Error: sigma must be strictly positive and finite.");
    if (!std::isfinite(prob) || (log_p ? prob>=0 : !(prob>0 && prob<1)))
        stop("Supply a probability strictly between zero and one or its log.");
    double p, alpha;
    validate_and_compute_parameters(gamma,p0,p,alpha);
    double target=log_p ? prob : std::log(prob);
    if (target>-M_LN2) {
        target=gal_complement(target);
        lower_tail=!lower_tail;
    }
    if (target==std::log(lower_tail ? p0 : 1-p0)) return mu;
    const auto below=[&](double t) {
        const double a=gal_value(t,p,alpha,lower_tail,false,gamma);
        if (std::isnan(a)) stop("Nonfinite exAL inversion");
        return lower_tail ? a<target : a>target;
    };
    double l=-1, r=1;
    while (below(r) && std::isfinite(r)) r*=2;
    while (!below(l) && std::isfinite(l)) l*=2;
    if (!std::isfinite(l) || !std::isfinite(r)) stop("Quantile outside floating-point range");
    for (int j=0;j<180;++j) {
        const double mid=l/2+r/2;
        if (mid==l || mid==r || r-l<=1e-13*(1+std::abs(mid))) return mu+sigma*mid;
        if (below(mid)) l=mid;
        else r=mid;
    }
    stop("exAL quantile bracket failed to contract");
}

// Function to generate Half-Normal(0,1) samples
double half_normal_sample() {
    return std::abs(R::rnorm(0.0, 1.0));
}

// Function to generate AL(p, 0, 1) samples
double al_sample(double p) {
    double U = R::runif(0.0, 1.0);
    return (U < p) ? std::log(U / (p)) / (1 - p) : -std::log((1 - U) / (1-p) ) / p;
}

// [[Rcpp::export(name = "rexal_cpp")]]
NumericVector rexal(int n, double p0 = 0.5, double mu = 0.0, double sigma = 1.0, double gamma = 0.0) {
    if (!(sigma>0) || !std::isfinite(sigma)) {
        stop("Error: sigma must be strictly positive.");
    }
    if (n <= 0) {
        stop("Error: n must be a positive integer.");
    }

    // Validate and compute parameters
    double p, alpha;
    validate_and_compute_parameters(gamma, p0, p, alpha);

    NumericVector samples(n);

    for (int i = 0; i < n; i++) {
        double y;

        if (std::abs(alpha) < EPSILON) {
            // Case: alpha = 0 (reduce to AL)
            y = al_sample(p);
        } else {
            // Case: General GAL
            double s = half_normal_sample();
            double x =  al_sample(p);
            y = x + alpha * s;
        }

        // Apply location-scale transformation
        samples[i] = mu + sigma * y;
    }

    return samples;
}
