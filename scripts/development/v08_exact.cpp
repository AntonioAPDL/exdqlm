// Validation only. Binary saturated AL regression with fixed scale,
// distinct one-hot coefficients and independent N(0,4) priors.
// Column j contains weights for group observations sorted by response.
// Positive, nonconstant within-group total weights are allowed.
#include <Rcpp.h>
#include <cmath>
#include <algorithm>
using namespace Rcpp;

// [[Rcpp::export]]
NumericMatrix v08_fit(NumericVector y, NumericMatrix weights, double tau, double s) {
  int n=y.size(), B=weights.ncol();
  if (weights.nrow()!=n || n<1 || !(tau>0 && tau<1) || !(s>0))
    stop("Invalid design");
  NumericMatrix out(B,7);
  colnames(out)=CharacterVector::create("vb","V","post","emp","sweeps","ess","mass");
  std::vector<double> logw(n+1), cm(n+1);
  for (int k=0;k<n;k++) if(!std::isfinite(y[k]) || (k && y[k]<=y[k-1])) stop("Non-distinct y");
  for(int j=0;j<B;j++) {
    const double *w=weights.begin()+n*j;
    double M=0, ss=0;
    for(int i=0;i<n;i++){
      if(!std::isfinite(w[i]) || w[i]<0) stop("Invalid weight");
      M+=w[i]; ss+=w[i]*w[i];
    }
    if(!(M>0)) stop("Empty cell");
    double L=0,cw=0,top=-INFINITY,emp=NA_REAL;
    for(int i=0;i<=n;i++) {
      const double h=(tau*M-cw)/s, m=4*h;
      const double l= i ? (y[i-1]-m)/2 : -INFINITY;
      const double u= i<n ? (y[i]-m)/2 : INFINITY;
      const double a=R::pnorm(l>0 ? -u : l,0,1,1,1);
      const double b=R::pnorm(l>0 ? -l : u,0,1,1,1);
      const double lp=b+std::log(-std::expm1(a-b));
      logw[i]=L/s + 2*h*h + lp;
      if(!std::isfinite(logw[i])) stop("Unresolved posterior mass");
      top=std::max(top,logw[i]);
      cm[i]=m+2*(std::exp(-.5*l*l-.9189385332046727-lp)-std::exp(-.5*u*u-.9189385332046727-lp));
      if(i<n){cw+=w[i];L+=w[i]*y[i];if(cw>=tau*M && std::isnan(emp))emp=y[i];}
    }
    double K=0,mp=0;
    for(int i=0;i<=n;i++) {
      const double p=std::exp(logw[i]-top);
      K+=p;mp+=p*cm[i];
    }
    double m=emp,V=1/M;int it=0;
    const double *yp=y.begin();
    // For asymmetric tails the conventional fixed point can take thousands
    // of sweeps. In (mean, sd), the same profiled objective is strongly
    // convex. Solve its score directly with safeguarded Newton.
    if(tau!=.5) {
      double h=std::sqrt(V),c=M*(.5-tau)/s;
      auto objective=[&](double m,double h){
        double v=.125*(m*m+h*h)-std::log(h)+c*m;
        for(int i=0;i<n;i++){
          double r=m-yp[i];
          v+=w[i]*std::sqrt(r*r+h*h)/(2*s);
        }
        return v;
      };
      for(it=1;it<=100;it++){
        double g=.25*m+c,b=.25*h-1/h,A=.25,T=.25+1/(h*h),D=0;
        for(int i=0;i<n;i++){
          double r=m-yp[i],q=r*r+h*h,u=w[i]/(2*s*std::sqrt(q));
          g+=u*r; b+=u*h; A+=u*h*h/q; T+=u*r*r/q; D-=u*h*r/q;
        }
        double det=A*T-D*D, dm=(T*g-D*b)/det,dh=(A*b-D*g)/det;
        double step=1;
        if(std::abs(dm)+std::abs(dh)<1e-11) break;
        double ref=objective(m,h);
        while ((std::abs(dm)+std::abs(dh)>=1e-7 || h-step*dh<=0) && (h-step*dh<=0 || objective(m-step*dm,h-step*dh)>ref-1e-4*step*(g*dm+b*dh)+1e-12) && step>1e-12)step*=.5;
        m-=step*dm;h-=step*dh;
      }
      V=h*h;
      if(it>100){m=emp; V=1/M;}
    }
    if(tau==.5 || it>100) for(it=1;it<=250000;it++){
      double P=.25,h=M*(tau-.5)/s;
      for(int i=0;i<n;i++){
        double d=yp[i]-m, u=w[i]/(2*s*std::sqrt(d*d+V));
        P+=u;h+=yp[i]*u;
      }
      double a=h/P,b=1/P;
      bool done=std::abs(a-m)<1e-10 && std::abs(b-V)<1e-11;
      m=a;V=b;
      if(done)break;
    }
    if(it>250000 || !std::isfinite(mp)) stop("Unresolved fit");
    out(j,0)=m;out(j,1)=V;out(j,2)=mp/K;out(j,3)=emp;
    out(j,4)=it;out(j,5)=M*M/ss;out(j,6)=M;
  }
  return out;
}
