# Rscript confirm_scalar.R OUTPUT [quick|standard|extended]
# One-core independent AL solver with production fixed-point spot checks.
# Use a normal optimized toolchain. Requires the development exdqlm and Rcpp.
library(exdqlm)
args <- commandArgs(TRUE)
dest <- if(length(args)) args[1] else "confirm"
mode <- if(length(args)>1) args[2] else "quick"
stopifnot(mode %in% c("quick","standard","extended"))
dir.create(dest, recursive=TRUE, showWarnings=FALSE)
here <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(), value=TRUE)[1])))
Rcpp::sourceCpp(file.path(here,"confirm_scalar.cpp"))
M <- switch(mode, quick=5L, standard=250L, extended=1000L)
B <- switch(mode, quick=19L, standard=399L, extended=999L)
n <- 41L
truth <- 2
probs <- c(.05,.95)
save_csv <- function(z, file) write.csv(z,file.path(dest,paste0(file,".csv")),row.names=FALSE)
RNGkind("Mersenne-Twister","Inversion","Rejection")
# For a Dirichlet(1,...,1) vector the first k masses sum to Beta(k,n-k).
# P(weighted median <= y[k]) = P(Binomial(n-1,0.5) <= k-1).
ranks <- 1+qbinom(probs,n-1L,.5)
# Number of observations below the true continuous median is Binomial(n,.5).
exact <- diff(pbinom(ranks-1,n,.5))
save_csv(data.frame(n=n,truth=truth,scale=.5,M=M,B=B,seed_offset=812000L,
                    low=ranks[1],high=ranks[2],exact_coverage=exact),"design")
interval <- function(draws) quantile(draws, probs, type=7, names=FALSE)
verify <- function(y,weight,ref,i,j) {
  fit <- exalStaticLDVB(y,matrix(1,n),p0=.5,al.ind=TRUE,fixed_sigma=.5,
                        V0=matrix(4),case_weights=weight,max_iter=5000,
                        tol=1e-10,n.samp=3,verbose=FALSE)
  stopifnot(fit$converged)
  # A constant global residual shift returns the empirical weighted median.
  cal <- predict(exal_calibrate(fit,"global"))$corrected[1]
  gap <- abs(c(cal=cal,m=as.numeric(fit$qbeta$m),v=as.numeric(fit$qbeta$V)) -
             ref[c("median","mean","variance")])
  stopifnot(max(gap)<1e-7)
  data.frame(sample=i,bootstrap=j-1L,median=gap[1],mean=gap[2],variance=gap[3],
             backend=fit$diagnostics$backend)
}
res <- vector("list",M)
checks <- list()
started <- proc.time()[3]
for(i in seq_len(M)) {
  set.seed(812000L+i)
  # The difference of independent Exp(1) draws is Laplace(scale=1),
  # exactly the AL at the median with the package baseline sigma=0.5.
  y <- sort(truth+rexp(n)-rexp(n))
  w <- matrix(rexp(n*B),nrow=n)
  w <- cbind(rep(1,n),sweep(w,2,colSums(w)/n,"/"))
  z <- scalar_al_refits(y,w)
  if(i<=min(6L,M)) for(j in c(1L,2L,B+1L))
    checks[[length(checks)+1L]] <- verify(y,w[,j],z[j,],i,j)
  # Exercise the production paired-refit interface on exactly the same
  # weights as the scalar solver. These 19 draws verify estimates, not coverage.
  if(i==1L) {
    base <- exalStaticLDVB(y,matrix(1,n),p0=.5,al.ind=TRUE,fixed_sigma=.5,
                           V0=matrix(4),max_iter=5000,tol=1e-10,
                           n.samp=3,verbose=FALSE)
    w19 <- t(w[,2:20])
    compare <- function(fit, method) {
      est <- exal_uncertainty(fit,B=19,weights=w19,newdata=matrix(1),
                             level=.90,seed=451)
      data.frame(bootstrap=1:19, method=method, package=est$draws[,1],
                 independent=z[2:20,method], backend=base$diagnostics$backend)
    }
    chk <- rbind(compare(base,"mean"),compare(exal_calibrate(base,"global"),"median"))
    stopifnot(max(abs(chk$package-chk$independent)) < 1e-7)
    save_csv(chk,"wrapper")
  }
  m <- z[1,"mean"]
  med <- z[1,"median"]
  qvb <- interval(z[-1,"mean"])
  qmed <- interval(z[-1,"median"])
  endpoints <- rbind(vb_gaussian=m+sqrt(z[1,"variance"])*qnorm(probs),
                     vb_paired=qvb, median_paired=qmed,
                     median_exact=y[ranks],vb_basic=2*m-rev(qvb),
                     median_basic=2*med-rev(qmed))
  low <- endpoints[,1]
  high <- endpoints[,2]
  res[[i]] <- data.frame(sample=i, method=rownames(endpoints),
                          estimate=c(m,m,med,med,m,med), low=low, high=high,
                          covered=low<=truth & high>=truth, width=high-low,
                          maxiter=max(z[,"iter"]), row.names=NULL)
}
out <- do.call(rbind,res)
save_csv(do.call(rbind,checks),"crosscheck")
save_csv(out,"intervals")
tab <- do.call(rbind,lapply(split(out,out$method),function(d) {
  p <- mean(d$covered)
  data.frame(method=d$method[1],coverage=p,mcse=sqrt(p*(1-p)/M),
             mean_width=mean(d$width),width_mcse=sd(d$width)/sqrt(M),
             bias=mean(d$estimate)-truth,bias_mcse=sd(d$estimate)/sqrt(M),
             rmse=sqrt(mean((d$estimate-truth)^2)))
}))
print(tab)
save_csv(tab,"summary")
diffs <- lapply(c("vb_gaussian","median_paired","median_exact"),function(ref) {
  ids <- out$method=="vb_paired"
  idx <- out$method==ref
  gap <- out$covered[ids]-out$covered[idx]
  de <- (out$estimate[ids]-truth)^2-(out$estimate[idx]-truth)^2
  data.frame(reference=ref,coverage_gap=mean(gap),coverage_mcse=sd(gap)/sqrt(M),
             mse_gap=mean(de),mse_mcse=sd(de)/sqrt(M))
})
save_csv(do.call(rbind,diffs),"paired_differences")
cat("Exact percentile ranks",ranks,"coverage",exact,"max sweeps",max(out$maxiter),
    "elapsed",proc.time()[3]-started,"\n")
