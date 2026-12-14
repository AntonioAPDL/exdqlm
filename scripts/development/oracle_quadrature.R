# Independent adaptive integration of the fixed-sigma variational gamma update.
# Usage: Rscript oracle_quadrature.R output_dir [quick|standard|extended]
suppressPackageStartupMessages(library(exdqlm))
args <- commandArgs(TRUE)
dest <- if(length(args)) args[1] else "oracle"
mode <- if(length(args)>1) args[2] else "standard"
stopifnot(mode %in% c("quick","standard","extended"))
dir.create(dest,showWarnings=FALSE,recursive=TRUE)
rate <- function(g,tau) {
  mass <- 2*pnorm(-abs(g))*exp(g^2/2)
  if(g<0) 1-(1-tau)/mass else tau/mass
}
oracle <- function(f) {
  T <- f$sig.init*f$observation_scale$offset
  e <- f$y-drop(f$X%*%f$qbeta$m)
  ee <- e^2+rowSums((f$X%*%f$qbeta$V)*f$X)
  v <- f$qv$E_v
  iv <- f$qv$E_inv_v
  h <- f$qs$E_s
  h2 <- f$qs$E_s2
  kern <- function(g) {
    p <- rate(g,f$p0)
    H <- if(g<0) g/p else g/(1-p)
    B <- 2/p+2/(1-p)
    A <- 1/p-1/(1-p)
    # Expected Gaussian likelihood under local factors and coefficient q.
    a <- (ee*iv-2*A*e+A^2*v)/T-2*H*h*(e*iv-A)+T*H^2*h2*iv
    dcauchy(g,log=TRUE)-sum(log(B)+a/B)/2
  }
  bd <- f$misc$bounds
  left <- optimize(kern,c(bd[1],0),maximum=TRUE)
  right <- optimize(kern,c(0,bd[2]),maximum=TRUE)
  cut <- c(bd[1],left$maximum,0,right$maximum,bd[2])
  peak <- max(kern(0),left$objective,right$objective)
  I <- function(k) sum(vapply(1:4,function(i) {
    integrate(function(g) g^k*exp(vapply(g,kern,numeric(1))-peak),cut[i],cut[i+1],
              rel.tol=1e-8,abs.tol=1e-11)$value
  },numeric(1)))
  Z <- I(0)
  c(mean=I(1)/Z,sd=sqrt(I(2)/Z-(I(1)/Z)^2))
}
scenarios <- data.frame(n=c(40,200,500,1000,5000),tau=c(.35,.35,.1,.05,.35),
                        gamma=c(.45,-.35,.8,.8,.45))
rows <- switch(mode,quick=1L,standard=1:4,extended=1:5)
K <- if(mode=="quick") c(16,48) else c(16,32,48,64,96,128,256)
ans <- list()
for(i in rows) {
  set.seed(743+i)
  n <- scenarios$n[i]
  x <- seq(-1,1,length.out=n)
  tau <- scenarios$tau[i]
  g <- scenarios$gamma[i]
  p <- rate(g,tau)
  H <- if(g<0) g/p else g/(1-p)
  s <- .25
  r <- 1+.4*x
  y <- 1+2*x+s*r*(rexp(n,p)-rexp(n,1-p)+H*abs(rnorm(n)))
  for(k in K) {
    z <- system.time(f <- exalStaticLDVB(y,cbind(1,x),tau,fixed_sigma=s,
      scale_model=exal_scale("known",offset=r,nodes=k),b0=c(1,2),V0=diag(2),
      tol=1e-7,max_iter=400,n.samp=2,verbose=FALSE))
    q <- f$qsiggam$structured$grid
    m <- sum(q$weight*q$gamma)
    sd <- sqrt(sum(q$weight*(q$gamma-m)^2))
    ref <- oracle(f)
    ans[[length(ans)+1]] <- data.frame(scenarios[i,],K=k,ok=f$converged,
      iter=f$iter,elbo=tail(f$misc$elbo,1),seconds=unname(z[3]),
      b0=f$qbeta$m[1],b1=f$qbeta$m[2],mean=m,sd=sd,adaptive_mean=ref[1],adaptive_sd=ref[2],
      mean_gap_sd=(m-ref[1])/ref[2],sd_ratio=sd/ref[2])
  }
  write.csv(do.call(rbind,ans),file.path(dest,"quadrature.csv"),row.names=FALSE)
}
print(do.call(rbind,ans))
