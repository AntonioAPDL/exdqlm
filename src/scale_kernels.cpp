// Deterministic scale model kernels. Random inputs come from R in serial
// order, independent of the selected backend. Internal use only.
#include <RcppArmadillo.h>
#include <algorithm>
#include <array>
#include <cmath>

using Rcpp::List;
using Rcpp::NumericVector;
using Rcpp::Named;

namespace {
constexpr double log_two = 0.69314718055994530942;
constexpr double half_log_2pi = 0.91893853320467274178;

// log(Phi(-x)) + x^2/2, evaluated without large cancellations.
double scaled_tail(double x) {
    if (x < 30) return R::pnorm(-x, 0, 1, true, true) + 0.5*x*x;
    const double a = 1 / (x*x);
    const double tail = a*(-1 + a*(3 + a*(-15 + a*(105 + a*(-945 + 10395*a)))));
    return -half_log_2pi - std::log(x) + std::log1p(tail);
}

// Uniform large-order expansion of K_nu(z). Generate Debye polynomials
// by the standard derivative/integral recurrence (DLMF 10.41.9).
// z may be tiny while nu grows with the total likelihood mass.
struct Debye {
    std::array<std::array<double, 25>, 9> coeff{};
    Debye() {
        coeff[0][0] = 1;
        for (int m=0; m<8; ++m) {
            for (int j=m; j<=3*m; j+=2) {
                const double c = coeff[m][j];
                coeff[m+1][j+1] += c*(0.5*j+0.125/(j+1));
                coeff[m+1][j+3] -= c*(0.5*j+0.625/(j+3));
            }
        }
    }
    double correction(double r, double nu) const {
        const double t = nu/r;
        double series = 0;
        for (int m=8; m>0; --m) {
            double poly = coeff[m][3*m];
            for (int j=3*m-2; j>=m; j-=2) poly = poly*t*t + coeff[m][j];
            // t^m / nu^m = r^{-m}, with alternating signs for K.
            series = -(series + poly)/r;
        }
        return std::log1p(series);
    }
};

double gig_log_integral(double k, double x, double y) {
    if (!std::isfinite(k) || !(x>0) || y<0 ||
        !std::isfinite(x) || !std::isfinite(y))
        Rcpp::stop("Invalid generalized inverse Gaussian parameters");
    if (y==0) {
        if (k>=0) Rcpp::stop("Improper inverse gamma kernel");
        return k*(std::log(x)-log_two) + std::lgamma(-k);
    }
    const double z = std::sqrt(x)*std::sqrt(y);
    const double nu = std::abs(k);
    if (nu >= 128) {
        static const Debye debye;
        const double r = std::hypot(k,z);
        const double log_mode = k<0 ? std::log(x)-std::log(r-k)
                                     : std::log(r+k)-std::log(y);
        return k*log_mode-r + half_log_2pi-0.5*std::log(r) + debye.correction(r,nu);
    }
    // Return a sentinel for the centered R integration fallback. Avoid
    // calling R's scaled Bessel routine when an overflow is predictable.
    if (z==0 || (nu>0 && z<=nu && std::lgamma(nu)-nu*(std::log(z)-log_two)+z>700))
        return NA_REAL;
    double work[130];
    const double K = R::bessel_k_ex(z,nu,2,work);
    if (!(K>0) || !std::isfinite(K)) return NA_REAL;
    return log_two + 0.5*k*(std::log(x)-std::log(y)) + std::log(K)-z;
}

void check_size(R_xlen_t n, std::initializer_list<R_xlen_t> sizes) {
    if (n<=0 || std::any_of(sizes.begin(), sizes.end(), [n](R_xlen_t m){return n!=m;}))
        Rcpp::stop("Inconsistent scale kernel vector lengths");
}
}

// [[Rcpp::export(rng = false)]]
NumericVector cpp_scale_logI(double k, NumericVector chi, NumericVector psi) {
    const R_xlen_t n = chi.size();
    check_size(n,{psi.size()});
    NumericVector out(n);
    for (R_xlen_t i=0; i<n; ++i)
        out[i] = gig_log_integral(k,chi[i],psi[i]);
    return out;
}

// [[Rcpp::export(rng = false)]]
NumericVector cpp_scale_six(NumericVector e, NumericVector e2, NumericVector u,
                           NumericVector v, NumericVector h, NumericVector h2,
                           NumericVector rm, NumericVector rp, NumericVector W) {
    const R_xlen_t n = e.size();
    check_size(n,{e2.size(),u.size(),v.size(),h.size(),h2.size(),rm.size(),rp.size(),W.size()});
    std::array<long double,6> sums{};
    for (R_xlen_t i=0; i<n; ++i) {
        sums[0] += W[i]*(rm[i]*u[i]*e2[i]);
        sums[1] += W[i]*(rm[i]*e[i]);
        sums[2] += W[i]*(rm[i]*v[i]);
        sums[3] += W[i]*(h[i]*u[i]*e[i]);
        sums[4] += W[i]*h[i];
        sums[5] += W[i]*(rp[i]*h2[i]*u[i]);
    }
    NumericVector out(6);
    for (int j=0; j<6; ++j) {
        out[j] = sums[j];
        if (!std::isfinite(out[j])) Rcpp::stop("Nonfinite scale sufficient statistic");
    }
    return out;
}

// [[Rcpp::export(rng = false)]]
NumericVector cpp_scale_logf(NumericVector e, NumericVector scale, double g, double tau) {
    const R_xlen_t n = e.size();
    if (scale.size()!=1) check_size(n,{scale.size()});
    if (!(tau>0 && tau<1) || !std::isfinite(g)) Rcpp::stop("Invalid shape or level");
    const double gamma = std::abs(g);
    const double lp = std::log(g<0 ? 1-tau : tau)-log_two-scaled_tail(gamma);
    if (lp>=0) Rcpp::stop("Shape outside exAL support");
    const double p = std::exp(lp), q = -std::expm1(lp);
    const double h = gamma/q, b = p*h;
    const double constant = lp + std::log(q) + (g==0 ? 0 : log_two);
    const double c = R::pnorm(-b,0,1,true,true);
    NumericVector out(n);
    for (R_xlen_t i=0; i<n; ++i) {
        const double t = scale[scale.size()==1 ? 0 : i];
        if (!(t>0) || !std::isfinite(t) || !std::isfinite(e[i]))
            Rcpp::stop("Invalid residual or observation scale");
        const double z = (g<0 ? -e[i] : e[i])/t;
        double a;
        if (g==0) {
            a = (z>0 ? -p : q)*z;
        } else if (z<=0) {
            a = q*z + scaled_tail(gamma);
        } else {
            const double w = z/h;
            a = scaled_tail(w+gamma)-0.5*w*w;
            // Complete the square before subtracting two tiny probabilities.
            const double v = w<=b ? scaled_tail(b-w)-0.5*w*w
                : 0.5*b*b-p*z + R::pnorm(w-b,0,1,true,true);
            const double diff = w<=b ? scaled_tail(b)-p*z-v
                : c-R::pnorm(w-b,0,1,true,true);
            if (diff<0) {
                const double term = v+std::log(-std::expm1(diff));
                a = std::max(a,term)+std::log1p(std::exp(-std::abs(a-term)));
            }
        }
        out[i] = constant-std::log(t)+a;
    }
    return out;
}

// [[Rcpp::export(rng = false)]]
NumericVector cpp_scale_vdraw(NumericVector x, NumericVector y,
                             NumericVector normal, NumericVector uniform) {
    const R_xlen_t n=x.size();
    check_size(n,{y.size(),normal.size(),uniform.size()});
    NumericVector out(n);
    for(R_xlen_t i=0; i<n; ++i) {
        if (!(x[i]>=0 && y[i]>0 && uniform[i]>=0 && uniform[i]<=1))
            Rcpp::stop("Invalid latent GIG inputs");
        const double z = normal[i]*normal[i];
        const double t = std::sqrt(z)+std::sqrt(z+4*std::sqrt(x[i])*std::sqrt(y[i]));
        const double r = t*t/(4*y[i]);
        const double ratio = std::sqrt(x[i])/std::sqrt(y[i])/r;
        out[i] = uniform[i]<=1/(1+ratio) ? r : r*ratio*ratio;
        if (!(out[i]>0) || !std::isfinite(out[i]))
            Rcpp::stop("Nonpositive or nonfinite latent GIG draw");
    }
    return out;
}

// [[Rcpp::export(rng = false)]]
List cpp_scale_sites(NumericVector e, NumericVector ee,
                     NumericVector h0, NumericVector h20, NumericVector rm,
                     NumericVector rp, NumericVector moments) {
    const R_xlen_t n = e.size();
    check_size(n,{ee.size(),h0.size(),h20.size(),rm.size(),rp.size()});
    if (moments.size()!=6) Rcpp::stop("Expected six mixed moments");
    const double U=moments[0], V1=moments[1], L=moments[2], T1=moments[3],
                 M=moments[4], K1=moments[5];
    NumericVector chi(n),psi(n),u(n),v(n),sd(n),m(n),h(n),h2(n),D(n),f(n),hv(n),hh(n);
    for (R_xlen_t i=0; i<n; ++i) {
        chi[i] = rm[i]*U*ee[i]-2*L*e[i]*h0[i]+rp[i]*T1*h20[i];
        psi[i] = rm[i]*M;
        if (!(chi[i]>0 && psi[i]>0)) Rcpp::stop("Degenerate local GIG site");
        u[i] = std::sqrt(psi[i])/std::sqrt(chi[i]);
        v[i] = 1/u[i]+1/psi[i];
        sd[i] = 1/std::sqrt(1+rp[i]*T1*u[i]);
        m[i] = sd[i]*sd[i]*(L*e[i]*u[i]-K1);
        const double a = m[i]/sd[i];
        if (a < -8) {
            // Continued fraction for inverse Mills ratio minus |a|.
            double tail=0;
            for (int j=24;j>=2;--j) tail = j/(tail-a);
            const double t=1/(tail-a);
            h[i] = sd[i]*t;
            h2[i] = sd[i]*sd[i]*tail*t;
            hh[i] = std::log(sd[i])+scaled_tail(-a)+0.5*(1-a*t+log_two-h2[i]);
        } else {
            const double lp = R::pnorm(a,0,1,true,true);
            const double mills=std::exp(R::dnorm(a,0,1,true)-lp);
            h[i] = m[i]+sd[i]*mills;
            h2[i] = sd[i]*sd[i]+m[i]*h[i];
            hh[i] = std::log(sd[i])+lp+0.5*(1-a*mills+log_two-h2[i]);
        }
        // chi*u = sqrt(chi*psi), psi*v = sqrt(chi*psi)+1.
        hv[i] = half_log_2pi - 0.5*std::log(psi[i])+0.5;
        D[i] = (M*v[i]+U*ee[i]*u[i])/2-V1*e[i];
        f[i] = T1*h2[i]*u[i]/2;
        if (!(h[i]>0 && h2[i]>0) || !std::isfinite(D[i]+f[i]+hh[i]+hv[i]))
            Rcpp::stop("Nonfinite variational site");
    }
    return List::create(Named("chi")=chi,Named("psi")=psi,Named("u")=u,Named("v")=v,
                        Named("sd")=sd,Named("m")=m,Named("h")=h,Named("h2")=h2,
                        Named("D")=D,Named("f")=f,Named("hv")=hv,Named("hh")=hh);
}

// [[Rcpp::export(rng = false)]]
List cpp_scale_logblock(arma::vec m, arma::mat C, const arma::mat& Z,
                        const arma::vec& d, const arma::vec& f, const arma::vec& W,
                        const arma::vec& prior_mean, const arma::mat& P) {
    const arma::uword p=Z.n_cols,n=Z.n_rows;
    if (!n || !p || m.n_elem!=p || C.n_rows!=p || C.n_cols!=p ||
        d.n_elem!=n || f.n_elem!=n || W.n_elem!=n || prior_mean.n_elem!=p ||
        P.n_rows!=p || P.n_cols!=p) Rcpp::stop("Invalid log scale block dimensions");
    // Copy both arguments before an update. RcppArmadillo inputs may be
    // non-owning views and the caller retains its previous iterate.
    arma::vec center(m);
    arma::mat cov(C);
    auto objective = [&](const arma::vec& mu, const arma::mat& V) {
        const arma::vec a=Z*mu, b=0.5*arma::sum((Z*V)%Z,1);
        const arma::vec dm = mu-prior_mean;
        arma::mat R;
        if (!arma::chol(R,V)) return -std::numeric_limits<double>::infinity();
        return arma::sum(arma::log(R.diag()))-
            0.5*(arma::dot(dm,P*dm)+arma::accu(P%V))-
            arma::dot(W,1.5*a+d%arma::exp(b-a)+f%arma::exp(b+a));
    };
    double current = objective(center,cov);
    if (!std::isfinite(current)) Rcpp::stop("Invalid initial log scale objective");
    bool stalled = true;
    for(int it=0;it<40;++it) {
        const arma::vec a=Z*center, b=0.5*arma::sum((Z*cov)%Z,1);
        const arma::vec l=d%arma::exp(b-a), r=f%arma::exp(b+a);
        const arma::mat K = P+Z.t()*(Z.each_col() % (W%(l+r)));
        arma::mat V;
        if (!arma::inv_sympd(V,arma::symmatu(K)))
            Rcpp::stop("Invalid log scale precision");
        const arma::vec h = V*(Z.t()*(W%(l-r-1.5))-P*(center-prior_mean));
        const arma::mat diff=V-cov;
        if (std::max(arma::abs(h).max(),arma::abs(diff).max())<1e-9) {
            stalled=false;
            break;
        }
        double alpha=1;
        while (alpha>1e-9) {
            const double next=objective(center+alpha*h,cov+alpha*diff);
            if (std::isfinite(next) && next>=current-1e-14*(1+std::abs(current))) {
                current=next;
                center+=alpha*h;
                cov+=alpha*diff;
                break;
            }
            alpha*=0.5;
        }
        if (alpha<=1e-9) break;
    }
    return List::create(Named("m")=NumericVector(center.begin(),center.end()),
                        Named("C")=cov,Named("stalled")=stalled);
}

// Weighted affine variational update in O(n+K) memory. One pass obtains
// the log normalizer, then another collects all needed expectations.
// [[Rcpp::export(rng = false)]]
List cpp_scale_affine(NumericVector z, NumericVector D, NumericVector f, NumericVector W,
                      NumericVector node, NumericVector width) {
    const R_xlen_t n=z.size(), K=node.size();
    check_size(n,{D.size(),f.size(),W.size()});
    check_size(K,{width.size()});
    NumericVector logw(K), w(K), rm(n), rp(n);
    for(R_xlen_t j=0; j<K; ++j) {
        if (!(width[j]>0)) Rcpp::stop("Invalid affine quadrature weight");
        long double sum = 0;
        for(R_xlen_t i=0; i<n; ++i) {
            const double t = z[i]*node[j], r=1+t;
            if (!(r>0)) Rcpp::stop("Affine scale outside positive support");
            sum += W[i]*(1.5*std::log1p(t)+D[i]/r+f[i]*r);
        }
        logw[j] = std::log(width[j])-sum;
        if (!std::isfinite(logw[j])) Rcpp::stop("Nonfinite affine objective");
        if (j%32==0) Rcpp::checkUserInterrupt();
    }
    const double peak = *std::max_element(logw.begin(),logw.end());
    long double mass=0;
    for(R_xlen_t j=0; j<K; ++j) {
        w[j]=std::exp(logw[j]-peak);
        mass+=w[j];
    }
    long double elog=0;
    for(R_xlen_t j=0; j<K; ++j) {
        w[j]/=mass;
        if (w[j]==0) continue;
        long double total=0;
        for(R_xlen_t i=0; i<n; ++i) {
            const double t=z[i]*node[j], r=1+t;
            rm[i]+=w[j]/r;
            rp[i]+=w[j]*r;
            total+=W[i]*std::log1p(t);
        }
        elog+=w[j]*total;
    }
    return List::create(Named("weight")=w,Named("rp")=rp,Named("rm")=rm,
                        Named("elog")=static_cast<double>(elog));
}
