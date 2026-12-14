# Rscript scripts/development/v04_refcheck.R OUTPUT
# Independent integration uses the saved local factors. A separate comparison
# against 768 nodes checks sensitivity of the whole iterative fit.
library(exdqlm)
options(exdqlm.scale_backend="cpp")
dest <- commandArgs(TRUE)[1]
dir.create(dest,recursive=TRUE,showWarnings=FALSE)
set.seed(747)
n <- 1000L
x <- seq(-1,1,length.out=n)
X <- cbind(1,x)
tau <- .05
rate <- function(g) {
  m <- 2*pnorm(-abs(g))*exp(g*g/2)
  ifelse(g<0,1-(1-tau)/m,tau/m)
}
g <- .8
p <- rate(g)
s <- .25
r <- 1+.4*x
y <- 1+2*x+s*r*(rexp(n,p)-rexp(n,1-p)+g/(1-p)*abs(rnorm(n)))
oracle <- function(f) {
  T <- s*r
  e <- y-drop(X%*%f$qbeta$m)
  ee <- e^2+rowSums((X%*%f$qbeta$V)*X)
  v <- f$qv$E_v
  iv <- f$qv$E_inv_v
  h <- f$qs$E_s
  h2 <- f$qs$E_s2
  kern <- function(g) {
    p <- rate(g)
    H <- if(g<0) g/p else g/(1-p)
    B <- 2/p+2/(1-p)
    A <- 1/p-1/(1-p)
    a <- (ee*iv-2*A*e+A^2*v)/T-2*H*h*(e*iv-A)+T*H^2*h2*iv
    dcauchy(g,log=TRUE)-sum(log(B)+a/B)/2
  }
  bd <- f$misc$bounds
  left <- optimize(kern,c(bd[1],0),maximum=TRUE,tol=1e-9)
  right <- optimize(kern,c(0,bd[2]),maximum=TRUE,tol=1e-9)
  peak <- max(kern(0),left$objective,right$objective)
  # Split at both modes with small subintervals around the peaks to avoid
  # falsely zero mass on the long right branch.
  cut <- sort(unique(c(bd,0,unlist(lapply(c(left$maximum,right$maximum),
    function(m) pmin(bd[2],pmax(bd[1],m+c(-.1,0,.1))))))))
  I <- function(fun) sum(vapply(seq_len(length(cut)-1),function(i)
    integrate(function(z) fun(z)*exp(vapply(z,kern,numeric(1))-peak),
              cut[i],cut[i+1],rel.tol=1e-10,abs.tol=1e-13)$value,numeric(1)))
  mass <- I(function(z) 1)
  m <- I(identity)/mass
  sd <- sqrt(I(function(z) (z-m)^2)/mass)
  # Rebuild the full beta precision and natural mean with the integrated
  # shape moments and the fixed N((1,2),I) prior.
  ib <- I(function(z) rate(z)*(1-rate(z))/2)/mass
  ab <- I(function(z) .5-rate(z))/mass
  hb <- I(function(z) z*ifelse(z<0,1-rate(z),rate(z))/2)/mass
  w <- ib*iv/T
  P <- diag(2)+crossprod(X,w*X)
  V <- solve(P)
  b <- solve(P,c(1,2)+drop(crossprod(X,w*y-ab/T-hb*h*iv)))
  list(m=m,sd=sd,b=b,V=V)
}
run <- function(k) {
  tm <- system.time(f <- exalStaticLDVB(y,X,tau,fixed_sigma=s,
    scale_model=exal_scale("known",offset=r,nodes=k),
    b0=c(1,2),V0=diag(2),n.samp=2,verbose=FALSE,tol=1e-7,max_iter=500))
  q <- f$qsiggam$structured$grid
  m <- sum(q$weight*q$gamma)
  sd <- sqrt(sum(q$weight*(q$gamma-m)^2))
  b <- f$qbeta$m
  V <- f$qbeta$V
  a <- oracle(f)
  pred <- drop(X%*%b)
  predSD <- sqrt(rowSums((X%*%V)*X))
  rec <- data.frame(nodes=k,converged=f$converged,iter=f$iter,
    elapsed=unname(tm[3]),node_ess=f$diagnostics$shape_node_ess,gamma_mean=m,
    gamma_sd=sd,log_sd=log(sd),integrated_mean=a$m,integrated_sd=a$sd,
    gamma_mean_gap_in_sd=(m-a$m)/a$sd,log_sd_gap=log(sd/a$sd),
    b0=b[1],b1=b[2],V00=V[1,1],V01=V[1,2],V11=V[2,2],
    beta_mean_update_gap=max(abs(b-a$b)),beta_cov_update_gap=max(abs(V-a$V)),
    readout_update_gap=max(abs(pred-drop(X%*%a$b))))
  list(rec=rec,pred=pred,predSD=predSD,V=V)
}
z <- lapply(c(384,640,768),run)
d <- do.call(rbind,lapply(z,function(j) {
  a <- j$rec
  a$max_cov_gap_vs768 <- max(abs(j$V-z[[3]]$V))
  a$max_readout_gap_vs768 <- max(abs(j$pred-z[[3]]$pred))
  a$max_readout_log_sd_gap_vs768 <- max(abs(log(j$predSD/z[[3]]$predSD)))
  a
}))
write.csv(d,file.path(dest,"refcheck.csv"),row.names=FALSE)
write.csv(do.call(rbind,lapply(z,function(j)
  data.frame(nodes=j$rec$nodes,x=x,readout=j$pred,sd=j$predSD,
             difference=j$pred-z[[3]]$pred))),
  file.path(dest,"refcheck_predictions.csv"),row.names=FALSE)
print(d,digits=8)
stopifnot(all(d$converged),max(d$max_readout_gap_vs768)<1e-4,
          max(abs(d$log_sd_gap))<1e-4,max(d$max_cov_gap_vs768)<1e-7)
