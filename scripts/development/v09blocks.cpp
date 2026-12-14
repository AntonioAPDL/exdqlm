// Validation-only, single-threaded emulator of the exponential-weight
// calendar procedure. One column per lead and scenario. Block sizes must
// divide the number of origins. Shared masses across all leads / scenarios.
#include <Rcpp.h>
#include <vector>
#include <cmath>
#include <algorithm>
#include <numeric>
// [[Rcpp::export]]
Rcpp::List v09block(Rcpp::NumericMatrix e,int L,int B,double tau){
 const int N=e.nrow(),K=e.ncol();
 if(L<1 || N%L || B<2 || !K || !N || !(tau>0 && tau<1)) Rcpp::stop("Invalid block options");
 const int nb=N/L;
 std::vector<double> w(B*nb),sum(B),ess(B);
 for(int i=0;i<nb;++i)for(int b=0;b<B;++b){
   const double x=R::rexp(1.);w[b*nb+i]=x;sum[b]+=x;ess[b]+=x*x;
 }
 for(int b=0;b<B;++b)ess[b]=sum[b]*sum[b]/ess[b];
 Rcpp::NumericMatrix out(B,K);
 std::vector<int> idx(N);
 for(int k=0;k<K;++k) {
   std::iota(idx.begin(),idx.end(),0);
   std::sort(idx.begin(),idx.end(),[&](int i,int j){return e(i,k)<e(j,k);});
   for(int b=0;b<B;++b) {
     double acc=0,target=tau*sum[b]*L;
     for(int j:idx){
       acc += w[b*nb+j/L];
       if(acc>=target){out(b,k)=e(j,k);break;}
     }
   }
 }
 return Rcpp::List::create(Rcpp::_["draws"]=out,Rcpp::_["ess"]=ess);
}
