# Invoke in separate R processes to isolate VmHWM by size and backend.
library(exdqlm)
a <- commandArgs(TRUE)
out <- a[1]; n <- as.integer(a[2]); backend <- a[3]
options(exdqlm.scale_backend=backend)
set.seed(n+29781)
x <- seq(-1,1,length.out=n); X <- cbind(1,x); y <- .2+x+exp(.4*x)*rnorm(n)
sm <- exal_scale("log",cbind(x),nodes=48)
highwater <- function() {
  if(!file.exists("/proc/self/status")) return(NA_real_)
  as.numeric(sub("[^0-9]*([0-9]+).*","\\1",grep("VmHWM",readLines("/proc/self/status"),value=TRUE)))/1024
}
row <- function(job,t,nsteps,status,rate,b) {
  data.frame(n,backend,job,wall_s=unname(t[3]),cpu_s=sum(t[1:2]),iterations=nsteps,
     converged=status,rate,rss_high_MiB=highwater(),intercept=b[1],slope=b[2])
}
t <- system.time(f <- exalStaticLDVB(y,X,.3,scale_model=sm,n.samp=8,max_iter=400,
                                      tol=1e-5,verbose=FALSE))
d <- row("LDVB",t,f$iter,f$converged && !f$diagnostics$grid_warning,NA_real_,f$qbeta$m)
if(n<=10000) {
  t <- system.time(m <- exalStaticMCMC(y,X,.3,scale_model=sm,n.burn=100,n.mcmc=300,
                                      verbose=FALSE))
  ess <- min(coda::effectiveSize(m$samp.beta))
  d <- rbind(d,row("MCMC_beta_ESS_per_s",t,400,NA,ess/t[3],colMeans(m$samp.beta)))
  f0 <- exalStaticLDVB(y,X,.3,al.ind=TRUE,scale_model=sm,n.samp=4,verbose=FALSE,tol=1e-5)
  t <- system.time(u <- exal_uncertainty(exal_calibrate(f0,"global"),B=12,
       newdata=X[1:2,,drop=FALSE],future_scale=cbind(x=x[1:2]),seed=761))
  d <- rbind(d,row("AL_refits_per_s",t,12,TRUE,12/t[3],f0$qbeta$m))
}
write.csv(d,file.path(out,paste0(backend,n,".csv")),row.names=FALSE)
