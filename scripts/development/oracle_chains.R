# Run with Rscript oracle_chains.R output_dir [quick|standard|extended]
# This script needs only the installed package and its dependencies.
suppressPackageStartupMessages(library(exdqlm))
args <- commandArgs(TRUE)
dest <- if (length(args)) args[1] else "oracle"
mode <- if (length(args)>1) args[2] else "standard"
stopifnot(mode %in% c("quick","standard","extended"))
dir.create(dest,showWarnings=FALSE,recursive=TRUE)
save_table <- function(x,f) write.csv(x,file.path(dest,paste0(f,".csv")),row.names=FALSE)
# Split and rank-normalise before calculating scale reduction and ESS.
# Within-chain autocovariances use divisor N. Geyer's initial positive
# monotone sequence truncates complete pairs and omits the final odd lag.
split_chains <- function(x) {
  h <- nrow(x)%/%2L
  cbind(x[seq_len(h),,drop=FALSE],x[nrow(x)-h+seq_len(h),,drop=FALSE])
}
score <- function(x) {
  matrix(qnorm((rank(x)-3/8)/(length(x)+1/4)),nrow(x))
}
vplus <- function(x) {
  w <- mean(apply(x,2,var))
  c(W=w, V=(1-1/nrow(x))*w+var(colMeans(x)))
}
rhat <- function(x) {
  u <- vplus(x)
  unname(sqrt(u[2]/u[1]))
}
ess <- function(x) {
  n <- nrow(x)
  v <- vplus(x)
  ac <- apply(x,2,function(z) as.numeric(acf(z,lag.max=n-1,type="covariance",plot=FALSE)$acf))
  rho <- 1-(v[1]-rowMeans(ac))/v[2]
  rho[1] <- 1
  a <- seq(1,n-1,2)
  pair <- rho[a]+rho[a+1L]
  idx <- which(pair<=0)
  if(length(idx)) pair <- head(pair,idx[1]-1L)
  length(x)/max(-1+2*sum(cummin(pair)),1/log10(length(x)))
}
diagnose <- function(mat) {
  x <- split_chains(mat)
  z <- score(x)
  h <- max(rhat(z),rhat(score(abs(x-median(x)))))
  tail_ess <- min(vapply(c(.05,.95),function(p) ess(1*(x<=quantile(x,p))),numeric(1)))
  data.frame(mean=mean(mat),sd=sd(mat),rank_rhat=h,bulk_ess=ess(z),
             tail_ess=tail_ess,mean_mcse=sd(mat)/sqrt(ess(x)))
}
set.seed(401)
tau <- .35
x <- seq(-1,1,length.out=20)
# AL can be generated as a difference of exponentials. Add an independent
# signed half-normal shift for the extended law.
g <- .4
p <- tau/(2*pnorm(-g)*exp(g^2/2))
y <- .4+.8*x+.4*exp(.35*x)*(rexp(length(x),p)-rexp(length(x),1-p)+g*abs(rnorm(length(x)))/(1-p))
X <- cbind(1,x)
Z <- cbind(x)
N <- switch(mode,quick=200L,standard=6000L,extended=20000L)
args_fit <- list(y=y,X=X,p0=tau,b0=c(0,0),V0=diag(2),a_sigma=3,b_sigma=1,
                 scale_model=exal_scale("log",Z=Z,precision=matrix(3)),
                 gamma_bounds=c(-.38,1),verbose=FALSE)
save_table(data.frame(x,y),"chain_fixture")
res <- list()
for(kernel in c("collapsed_slice","slice","marginal")) {
  chains <- lapply(1:4,function(i) {
    set.seed(5170+i+10*length(res))
    # Near-unit positive weights choose the marginal sampler. This is a
    # diagnostic at a perturbation of O(1e-12), not an identical target.
    q <- c(-1,-.3,.3,1)[i]
    config <- list(n.mcmc=N,n.burn=max(100L,N%/%5L),init=list(
      beta=c(q,-q),delta=.6*q,gamma=.25+.55*q,sigma=exp(q)))
    if(kernel=="marginal") config$case_weights <- 1+1e-12*x else config$mh.proposal <- kernel
    f <- do.call(exalStaticMCMC,c(args_fit,config))
    v <- cbind(as.matrix(f$samp.beta),f$observation_scale$draws,
               as.numeric(f$samp.sigma),as.numeric(f$samp.gamma))
    colnames(v) <- c("intercept","slope","delta","sigma","gamma")
    v
  })
  ans <- do.call(rbind,lapply(1:5,function(j) {
    a <- sapply(chains,function(z) z[,j])
    data.frame(kernel=kernel,parameter=colnames(chains[[1]])[j],diagnose(a))
  }))
  ans$passed <- with(ans,rank_rhat<1.01 & bulk_ess>1000 & tail_ess>400 & mean_mcse<.02*sd)
  res[[kernel]] <- ans
  save_table(do.call(rbind,res),"chain_diagnostics")
  print(ans)
}
a <- res[[1]]
d <- do.call(rbind,lapply(res[-1],function(b) {
  data.frame(from=a$kernel,to=b$kernel,parameter=a$parameter,mean_diff=b$mean-a$mean,
             combined_se=sqrt(a$mean_mcse^2+b$mean_mcse^2))
}))
d$standardized <- d$mean_diff/d$combined_se
save_table(d,"kernel_contrasts")
print(d)
vb <- do.call(exalStaticLDVB,c(args_fit,list(n.samp=10000,tol=1e-8)))
stopifnot(vb$converged)
m <- c(vb$qbeta$m,vb$observation_scale$q$m,vb$qsiggam$sigma_mean,vb$qsiggam$gamma_mean)
v <- c(diag(vb$qbeta$V),vb$observation_scale$q$V,var(as.numeric(vb$samp.sigma)),var(as.numeric(vb$samp.gamma)))
save_table(data.frame(parameter=a$parameter,mcmc_mean=a$mean,vb_mean=m,
          mean_diff_in_mcmc_sd=(m-a$mean)/a$sd,variance_ratio=v/a$sd^2),"vb_comparison")
