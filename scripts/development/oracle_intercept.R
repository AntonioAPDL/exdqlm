# Intercept-only AL. Reference posterior uses adaptive integration split at
# every residual kink. The generator uses differences of exponentials.
# Usage: Rscript oracle_intercept.R output_dir [quick|standard|extended]
suppressPackageStartupMessages(library(exdqlm))
args <- commandArgs(TRUE)
dest <- if(length(args)) args[1] else "oracle"
mode <- if(length(args)>1) args[2] else "standard"
stopifnot(mode %in% c("quick","standard","extended"))
dir.create(dest,showWarnings=FALSE,recursive=TRUE)
save_table <- function(x,f) write.csv(x,file.path(dest,paste0(f,".csv")),row.names=FALSE)
reference <- function(y,tau,s,truth=2,b_sd=2,full=TRUE) {
  a <- sort(y)
  cut <- c(-Inf,unique(a),Inf)
  n <- length(y)
  A <- c(0,cumsum(a))
  log_joint <- function(b) {
    j <- findInterval(b,a)
    loss <- tau*A[n+1]-A[j+1]+b*(j-tau*n)
    dnorm(b,0,b_sd,log=TRUE)+n*log(tau*(1-tau)/s)-loss/s
  }
  peak <- optimize(log_joint,range(c(-10,10,y)),maximum=TRUE,tol=1e-10)$objective
  I <- function(lo,hi,power=0) integrate(function(b) b^power*exp(log_joint(b)-peak),
                                        lo,hi,abs.tol=1e-14,rel.tol=1e-10)$value
  J <- function(power) mapply(I,head(cut,-1),tail(cut,-1),power)
  mass <- J(0)
  Z <- sum(mass)
  F <- function(b) {
    j <- findInterval(b,cut)
    (sum(mass[seq_len(j-1)])+I(cut[j],b))/Z
  }
  Q <- function(p) uniroot(function(b) F(b)-p,range(c(-20,20,a)),tol=1e-11)$root
  if(!full) return(F(truth))
  mean <- sum(J(1))/Z
  c(log_evidence=peak+log(Z),mean=mean,sd=sqrt(sum(J(2))/Z-mean^2),
    median=Q(.5),lower=Q(.025),upper=Q(.975),cdf_truth=F(truth))
}
fit <- function(y,tau,s,n,burn,thin=1L) {
  exalStaticMCMC(y,matrix(1,length(y)),tau,V0=matrix(4),fixed_sigma=s,al.ind=TRUE,
                 n.burn=burn,n.mcmc=n,thin=thin,verbose=FALSE)
}
generate <- function(n,b,tau,s) b+s*(rexp(n,tau)-rexp(n,1-tau))
B <- switch(mode,quick=400L,standard=8000L,extended=30000L)
bench <- list()
for(n in c(10,30,100,500)) {
  set.seed(720+n)
  y <- generate(n,2,.5,.5)
  z <- as.numeric(fit(y,.5,.5,B,B%/%4)$samp.beta)
  vb <- exalStaticLDVB(y,matrix(1,n),.5,V0=matrix(4),fixed_sigma=.5,al.ind=TRUE,
                       tol=1e-9,n.samp=2,verbose=FALSE)
  ref <- reference(y,.5,.5)
  mean_se <- sd(z)/sqrt(as.numeric(coda::effectiveSize(z)))
  ans <- data.frame(n=n,t(ref),mcmc_mean=mean(z),mcmc_sd=sd(z),mean_se=mean_se,
                    mcmc_z=(mean(z)-ref["mean"])/mean_se,
                    mcmc_median=median(z),mcmc_lower=quantile(z,.025),mcmc_upper=quantile(z,.975),
                    mcmc_cdf_truth=mean(z<2),vb_mean=vb$qbeta$m,vb_sd=sqrt(vb$qbeta$V[1,1]),
                    elbo=tail(vb$misc$elbo,1),vb_converged=vb$converged)
  stopifnot(vb$converged,ans$elbo<=ans$log_evidence+1e-7)
  bench[[length(bench)+1]] <- ans
  save_table(do.call(rbind,bench),"intercept")
}
print(do.call(rbind,bench))
M <- switch(mode,quick=8L,standard=100L,extended=500L)
sbc <- lapply(seq_len(M),function(j) {
  set.seed(74000+j)
  b <- rnorm(1,0,2)
  y <- generate(12,b,.35,.5)
  pit <- reference(y,.35,.5,b,full=FALSE)
  v <- fit(y,.35,.5,49,100,thin=10L)$samp.beta
  # Ranks have 50 possible values, supporting ten equal-sized bins.
  data.frame(id=j,truth=b,pit=pit,rank=sum(v<b))
})
sbc <- do.call(rbind,sbc)
save_table(sbc,"sbc")
print(c(pit_mean=mean(sbc$pit),rank_mean=mean(sbc$rank)))
print(table(factor(sbc$rank%/%5,levels=0:9)))
