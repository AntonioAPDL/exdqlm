# Usage: Rscript scripts/development/dynamic.R results/dynamic [replications]
# Requires the installed development package. All files are written below out.
library(exdqlm)
args <- commandArgs(TRUE)
out <- if(length(args)) args[1] else "results/dynamic"
B <- if(length(args)>1) as.integer(args[2]) else 20L
dir.create(out,recursive=TRUE,showWarnings=FALSE)
save_csv <- function(x,name) write.csv(x,file.path(out,paste0(name,".csv")),row.names=FALSE)
options(exdqlm.scale_backend="cpp")
stopifnot(identical(getFromNamespace(".scale_backend","exdqlm")(),"cpp"))
set.seed(6823)

# Test Gaussian AR forecasts exactly in the state layer. Start at a known
# terminal value, then use AR transition phi with either constant or scheduled
# Gaussian innovations. The AL observation draw has an extra noise component
# and so is deliberately excluded from this exact Gaussian identity.
M <- polytrendMod(1,1.3,0)
f <- exdqlmLDVB(c(-1,.7,2.1),.3,M,1,evolution=matrix(0),fix.sigma=TRUE,
                 sig.init=.4,dqlm.ind=TRUE,verbose=FALSE,n.samp=8)
phi <- .7
h <- 1:6
paths <- 12000L
oracle <- lapply(c("constant","varying"),function(regime) {
  s <- if(regime=="constant") rep(1,length(h)) else exp(.5*sin(2*pi*h/6))
  v <- vapply(h,function(j) sum((s[1:j]*phi^(j-seq_len(j)))^2),numeric(1))
  mu <- 1.3*phi^h
  z <- predict(f,3,length(h),matrix(1),matrix(phi),future_evolution=array(s^2,c(1,1,length(h))),
               return.draws=TRUE,joint_path=TRUE,n.samp=paths,seed=813)
  expected <- mu+qnorm(.3)*sqrt(v)
  estimated <- apply(z$signal_draws,1,quantile,probs=.3,names=FALSE)
  se <- sqrt(v*.3*.7/paths)/dnorm(qnorm(.3))
  expected_cov <- outer(h,h, function(i,j) v[pmin(i,j)]*phi^abs(i-j))
  empirical_cov <- cov(t(z$signal_draws))
  stopifnot(max(abs(z$fQ-v))<1e-12,max(abs(z$ff-mu))<1e-12,
            max(abs(estimated-expected)/se)<5,
            max(abs(empirical_cov-expected_cov)/
                sqrt((expected_cov^2+outer(v,v))/paths))<5)
  data.frame(regime,h,mean=z$ff,variance=z$fQ,expected,estimated,se)
})
save_csv(do.call(rbind,oracle),"AR_gaussian_oracle")

# Numerical and speed checks with irregular missingness, time-varying
# nonsymmetric transitions, correlated rank-one shocks, and a long gap.
state <- getFromNamespace(".scale_state","exdqlm")
n <- 150L
obs <- rep(TRUE,n)
obs[c(1,7,14:55,96,101,111,117)] <- FALSE
design <- rbind(1,sin(1:n),cos(1:n))
G <- array(matrix(c(.9,.2,0,.1,.8,.1,0,0,.91),3),c(3,3,n))
G[2,3,] <- .2*sin(1:n)
covs <- array(tcrossprod(c(.1,-.25,.3)),c(3,3,n))
dyn <- list(model=list(m0=c(.3,.9,-.3),C0=diag(3)),F=design,G=G,Q=covs,obs=obs)
y <- rnorm(sum(obs))
v <- exp(runif(sum(obs),-3,2))
compare <- function(backend) {
  options(exdqlm.scale_backend=backend)
  set.seed(76)
  z <- state(dyn,y,v,TRUE)
  time <- replicate(3,system.time(for(i in 1:15) state(dyn,y,v,TRUE))[["elapsed"]]/15)
  list(z=z,ms=median(time)*1000)
}
r <- compare("R")
cc <- compare("cpp")
a <- c("sm","sC","fm","fC","lag","neg_kl","variance","signal","path")
gap <- vapply(a,function(k) max(abs(r$z[[k]]-cc$z[[k]])),numeric(1))
stopifnot(max(gap)<2e-6)
save_csv(data.frame(stat=a,max_abs=gap),"state_parity")
save_csv(data.frame(backend=c("R","cpp"),median_ms=c(r$ms,cc$ms)),"state_speed")

# Paired local level pilot. The true conditional quantile given the simulated
# state is that state at every index under both noise laws. This study measures
# latent trajectory estimation and held-out observation check loss separately.
# The comparison uses the same prior and fixed true evolution variance for
# all fits. Known scales are oracle benchmarks and never candidate winners.
one <- function(rep_id,law) {
  set.seed(29000+rep_id)
  n <- 50L
  h <- 1:5
  t <- seq_len(n+length(h))
  tau <- .3
  b <- sin(2*pi*t/12)
  x <- cumsum(rnorm(length(t),sd=.1))
  r <- exp(.5*b)
  e <- if(law=="Gaussian") rnorm(length(t))-qnorm(tau) else
    rexal(length(t),tau,0,.3,.55)
  y <- x+r*e
  train <- y[1:n]
  train[c(14:17,24,31)] <- NA
  cfg <- expand.grid(family=c("AL","exAL"),scale=c("constant","log","known"),
                     stringsAsFactors=FALSE)
  do.call(rbind,lapply(seq_len(nrow(cfg)),function(j) {
    a <- cfg[j,]
    sm <- switch(a$scale,constant=exal_scale(nodes=32),
                 log=exal_scale("log",Z=matrix(b[1:n]),nodes=32,extrapolate=TRUE),
                 known=exal_scale("known",offset=r[1:n],nodes=32))
    future <- switch(a$scale,constant=NULL,log=matrix(b[n+h]),known=r[n+h])
    set.seed(71000+rep_id)
    fit <- exdqlmLDVB(train,tau,polytrendMod(1,0,1),1,evolution=matrix(.01),
              scale_model=sm,dqlm.ind=a$family=="AL",n.samp=100,
              vb_control=list(max_iter=400,tol=1e-5),verbose=FALSE)
    fc <- predict(fit,n,length(h),matrix(1),matrix(1),future_evolution=matrix(.01),
                  future_scale=future,return.draws=TRUE,joint_path=TRUE,
                  predictive_method="mixture",seed=78+rep_id)
    stopifnot(all(is.finite(fc$predictive_quantile)))
    pred <- fc$predictive_quantile
    e <- y[n+h]-pred
    data.frame(rep_id,law,family=a$family,scale=a$scale,ok=fit$converged,
               steps=fit$iter,latent_mse=mean((drop(fit$theta.out$sm)-x[1:n])^2),
               loss=mean(e*(tau-(e<0))),hits=mean(e<=0))
  }))
}
pairs <- expand.grid(rep_id=seq_len(B),law=c("Gaussian","exAL"),stringsAsFactors=FALSE)
pilot <- do.call(rbind,lapply(seq_len(nrow(pairs)),function(i) one(pairs$rep_id[i],pairs$law[i])))
save_csv(pilot,"local_level")
print(aggregate(cbind(ok,latent_mse,loss,hits)~law+family+scale,pilot,mean))
# Compute paired differences only where every method converged. Disclose
# failed fits and report the paired sample size even for the oracle rows.
pilot$eligible <- as.logical(ave(as.numeric(pilot$ok),pilot$law,pilot$rep_id,FUN=min))
z <- merge(subset(pilot,eligible & family=="exAL"),subset(pilot,eligible & family=="AL"),
           by=c("rep_id","law","scale"),suffixes=c("_exal","_al"))
if(nrow(z)) {
  diff <- do.call(rbind,lapply(split(z,interaction(z$law,z$scale,drop=TRUE)),function(d) {
    loss <- d$loss_exal-d$loss_al
    mse <- d$latent_mse_exal-d$latent_mse_al
    data.frame(law=d$law[1],scale=d$scale[1],n=nrow(d),diff_mse=mean(mse),
               se_mse=sd(mse)/sqrt(nrow(d)),diff_loss=mean(loss),se_loss=sd(loss)/sqrt(nrow(d)))
  }))
  save_csv(diff,"paired_exAL_minus_AL")
}
