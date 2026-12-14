// Independent readout fixture. Columns of beta are ordered by level within draw.
#include <Rcpp.h>
#include <array>
#include <algorithm>
#include <cmath>
using namespace Rcpp;

namespace {
using Grid = std::array<double,7>;
const Grid tau = {{.05,.1,.25,.5,.75,.9,.95}};
void project(Grid& q) {
  int n=0, w[7]; Grid a{};
  for(double z:q) {
    a[n]=z; w[n++]=1;
    while(n>1 && a[n-2]>a[n-1]) {
      int j=n-2;
      a[j]=(w[j]*a[j]+w[j+1]*a[j+1])/(w[j]+w[j+1]);
      w[j]+=w[j+1]; --n;
    }
  }
  int k=0;
  for(int j=0;j<n;++j) for(int i=0;i<w[j];++i) q[k++]=a[j];
}
double inv(const Grid& q,double u,double cap) {
  u=std::max(1e-10,std::min(1.-1e-10,u));
  if(u<=tau[0]) return q[0]+std::min(cap,(q[1]-q[0])/std::log(2.))*std::log(u/.05);
  if(u>=tau[6]) return q[6]-std::min(cap,(q[6]-q[5])/std::log(2.))*std::log((1-u)/.05);
  int j=0;
  while(tau[j+1]<u) ++j;
  return q[j]+(q[j+1]-q[j])*(u-tau[j])/(tau[j+1]-tau[j]);
}
}

// [[Rcpp::export]]
NumericMatrix pilot_paths(NumericMatrix beta, NumericMatrix init, NumericMatrix u,
                          NumericVector delta, bool scaled, double cap) {
  int n=init.nrow(), P=u.nrow();
  if(n<1 || P<1 || init.ncol()!=3 || u.ncol()!=20*n || delta.size()!=7 ||
     beta.nrow()!=4 || beta.ncol()<7 || beta.ncol()%7 || P%(beta.ncol()/7) || !(cap>0))
    stop("Invalid pilot dimensions or tail cap");
  for(const auto& a : {beta,init,u}) for(double v:a) if(!R_finite(v)) stop("Invalid input");
  for(double v:delta) if(!R_finite(v)) stop("Invalid correction");
  NumericMatrix out(n*5,10);
  std::vector<double> v(P),a(P),b(P),pool(32*P);
  for(int i=0;i<n;++i) {
    checkUserInterrupt();
    std::fill(v.begin(),v.end(),init(i,0));
    std::fill(a.begin(),a.end(),init(i,1));
    std::fill(b.begin(),b.end(),init(i,2));
    int row=i*5;
    for(int h=1;h<=20;++h) {
      bool report=(h==1 || h==3 || h==5 || h==10 || h==20);
      int before=0, after=0; Grid first{}; bool same=true;
      for(int r=0;r<P;++r) {
        a[r]=std::tanh(.45*a[r]+.6*v[r]); b[r]=std::tanh(-.5*b[r]+a[r]);
        int m=(r%(beta.ncol()/7))*7;
        Grid q;
        for(int j=0;j<7;++j)
          q[j]=beta(0,m+j)+v[r]*beta(1,m+j)+a[r]*beta(2,m+j)+b[r]*beta(3,m+j);
        before+=!std::is_sorted(q.begin(),q.end());
        double width=scaled?std::max(1e-6,q[4]-q[2]):1.;
        for(int j=0;j<7;++j) q[j]+=delta[j]*width;
        after+=!std::is_sorted(q.begin(),q.end());
        project(q);
        if(report) {
          if(!r) first=q;
          for(int j=0;j<7;++j) if(std::abs(first[j]-q[j])>1e-12) same=false;
          for(int l=0;l<32;++l) pool[32*r+l]=inv(q,(l+.5)/32,cap);
        }
        v[r]=inv(q,u(r,20*i+h-1),cap);
        if(!R_finite(v[r])) stop("Nonfinite transition");
      }
      if(report) {
        if(!same) std::sort(pool.begin(),pool.end());
        for(int j=0;j<7;++j) {
          double x=tau[j]*(pool.size()+1./3.)-2./3.;
          size_t k=static_cast<size_t>(x);
          out(row,j)=same?first[j]:pool[k]+(x-k)*(pool[k+1]-pool[k]);
        }
        out(row,7)=double(before)/P; out(row,8)=double(after)/P; out(row,9)=h; ++row;
      }
    }
  }
  return out;
}
