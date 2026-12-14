# Rscript replay.R V05_path [successes]
# Reconstruct the remaining unsuccessful rows of scripts/development/shrinkage.R.
# Preserve the historical attempt IDs. The other four rows already have panel traces.
library(exdqlm)
d <- commandArgs(TRUE)[1]
a <- read.csv(file.path(d,"archived.csv"))
a$i <- seq_len(nrow(a))
b <- subset(a,vb & prior=="rhs" & converged & !collapse)
a <- subset(a,vb & (!converged | collapse))
a$panel_id <- c(16,24,25,26)[1 + !a$al + 2*a$hetero]
a$panel_id[a$scenario!=1] <- NA
stopifnot(nrow(a)==22, sum(a$collapse)==12,sum(a$prior=="rhs_ns")==6)
write.csv(a,file.path(d,"archived_failures.csv"),row.names=FALSE)
check_success <- "successes" %in% commandArgs(TRUE)
pool <- if(check_success) b else subset(a,is.na(panel_id))
filename <- if(check_success) "replay_successes.csv" else "replay.csv"
replay <- function(k) {
  meta <- pool[k,]
  with(meta,{
    set.seed(71700+100*scenario+replicate)
    L <- chol(rho^abs(outer(2:p,2:p,"-")))
    gen <- function(m) cbind(1,matrix(rnorm(m*(p-1)),m)%*%L)
    X <- gen(n); T0 <- gen(1000)
    b <- c(1,2,-1.5,rep(0,p-3))
    z <- seq(-1,1,length.out=n)
    y <- drop(X%*%b)+exp(hetero*.5*z)*rnorm(n)
    sm <- if(hetero) exal_scale("log",Z=cbind(z),nodes=32) else exal_scale(nodes=32)
    ctrl <- list(tau0=.25,init_tau=start,warn_on_collapse=FALSE)
    fit <- exalStaticLDVB(y,X,.5,al.ind=al,scale_model=sm,beta_prior=prior,
      beta_prior_controls=ctrl,max_iter=1200L,verbose=FALSE,n.samp=4)
    s <- fit$beta_prior$summary
    tr <- fit$diagnostics$elbo
    write.csv(data.frame(iter=seq_along(tr),objective=tr),file.path(d,paste0("objective",i,".csv")),row.names=FALSE)
    st <- fit$beta_prior$state
    prec <- if(prior=="rhs_ns") exdqlm:::.static_rhs_ns_expected_prec_vb(st,fit$beta_prior$controls) else
      exdqlm:::.static_rhs_expected_prec_vb(st,fit$beta_prior$controls)
    data.frame(i,prior,n,p,al,hetero,start,iter,updated_iter=fit$iter,
      updated_converged=fit$converged,updated_collapse=s$collapse_flag,
      scale_boundary=isTRUE(s$scale_boundary),tau=s$tau,precision=median(prec[-1]),
      change=fit$diagnostics$change,objective=fit$diagnostics$objective,objective_last=tail(tr,1),
      slope1=fit$qbeta$m[2],slope2=fit$qbeta$m[3],test_rmse=sqrt(mean((T0%*%(fit$qbeta$m-b))^2)))
  })
}
results <- list()
for(k in order(pool$prior!="rhs_ns",pool$p)) {
  ans <- tryCatch(replay(k),error=identity)
  if(inherits(ans,"error")) {
    message("Failure for row ",pool$i[k],": ",conditionMessage(ans))
    next
  }
  results[[as.character(k)]] <- ans
  print(ans)
  write.csv(do.call(rbind,results),file.path(d,filename),row.names=FALSE)
}
stopifnot(length(results)==nrow(pool))
