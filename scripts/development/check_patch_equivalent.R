# R006 independent joint/conditional check. Not a copy of maintainer v2.
library(exdqlm)
set.seed(610)
ns <- function(x)getFromNamespace(x,"exdqlm")
out <- list()
# Test both the explicit and the legacy negative-order GIG generators
# at small psi and general shapes. Reference uses independent integration.
for(n in c(8,500,1300)){
 for(g in c(-.21,1e-9,.3)){
  v=seq(.5,1.5,length.out=n);h=seq(.3,1.1,length.out=n);e=sin(seq_len(n))
  tau=.4
  ss=ns(".exal_sigmagam_stats_from_vectors")(e,1/v,v,h,a_sigma=2.1,b_sigma=1.1)
  t=ns(".exal_sigmagam_terms")(g,ss,tau)
  P=2*pnorm(-abs(g))*exp(g^2/2)
  p=if(g>0)tau/P else 1-(1-tau)/P
  A=(1-2*p)/(p*(1-p));B=2/(p*(1-p));H=abs(g)/(as.numeric(g>0)-p)
  x=sum((e-A*v)^2/(B*v))+2*(sum(v)+1.1)
  y=sum((H*h)^2/(B*v));k=-1.5*n-2.1
  m=log(x/(sqrt(k*k+x*y)-k))
  lk=function(z)k*z-x*exp(-z)/2-y*exp(z)/2
  I=function(j)integrate(function(d)d^j*exp(lk(m+d)-lk(m)),-Inf,Inf,rel.tol=1e-11,abs.tol=1e-14)$value
  mu=m+I(1)/I(0);V=I(2)/I(0)-(mu-m)^2
  ref=lk(m)+log(I(0))-.5*n*log(B)+sum(H*h*(e-A*v)/(B*v))
  actual=ns(".exal_sigmagam_collapsed_log_gamma")(g,ss,tau,get_gamma_bounds(tau),function(a)0)
  R=10000
  for(engine in c("legacy","explicit")){
    z=log(if(engine=="legacy")ns(".sample_gig_devroye_required")(R,t$k,t$psi,t$chi)[,1] else
      replicate(R,ns(".scale_drawS")(t$k,t$chi,t$psi)))
    out[[length(out)+1]]=data.frame(n,g,engine,joint_err=abs(actual-ref),
      mean_z=(mean(z)-mu)/sqrt(V/R),variance_ratio=var(z)/V,
      variance_err=abs(ns(".exal_gig_varlog")(t$k,t$chi,t$psi)-V))
  }
 }
}
d=do.call(rbind,out);write.csv(d,"conditional.csv",row.names=FALSE)
print(d)
stopifnot(max(d$joint_err)<1e-7,max(d$variance_err)<1e-7,max(abs(d$mean_z))<5,
          max(abs(d$variance_ratio-1))<.08)
