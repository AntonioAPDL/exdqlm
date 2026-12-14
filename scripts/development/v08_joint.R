# Rscript v08_joint.R OUTPUT [workers]  -- diagnostic only
suppressPackageStartupMessages(library(exdqlm))
a <- commandArgs(TRUE); out <- a[1]; cores <- as.integer(a[2])
stopifnot(cores %in% 1:2)
dir.create(out,recursive=TRUE,showWarnings=FALSE)
options(exdqlm.scale_backend="cpp")
RNGkind("Mersenne-Twister","Inversion","Rejection")
# Separate history IDs, same realizations and weights across algorithms.
jobs <- data.frame(id=c(1,1,2,2,3,3,1,1),
  engine=c(rep(c("LDVB","MCMC"),3),"LDVB","LDVB"),
  prior=c(rep("ridge",6),"rhs_ns","rhs"),B=c(rep(c(39,5),3),7,3))
write.csv(jobs,file.path(out,"jobs.csv"),row.names=FALSE)
task <- function(k) {
  row <- jobs[k,]
  path <- file.path(out,sprintf("task%02d",k))
  dir.create(path,recursive=TRUE,showWarnings=FALSE)
  n <- 70L; tau <- .25; p <- .25/(2*pnorm(-.35)*exp(.35^2/2))
  set.seed(706100+row$id)
  x <- seq(-1,1,length.out=n)
  X <- cbind(intercept=1,x)
  g <- .35; scale <- .25*exp(.5*x)
  y <- .2+.6*x+scale*(rexp(n,p)-rexp(n,1-p)+g*abs(rnorm(n))/(1-p))
  W <- matrix(rexp(39*n),39,n); W <- n*W/rowSums(W)
  if(row$prior!="ridge") {
    noise <- matrix(rnorm(n*6),n,6)
    colnames(noise) <- paste0("noise",1:6)
    X <- cbind(X,noise)
  }
  W <- W[seq_len(row$B),,drop=FALSE]
  saveRDS(list(y=y,X=X,W=W),file.path(path,"inputs.rds"))
  x0 <- c(-.75,0,.75)
  X0 <- cbind(1,x0,matrix(0,length(x0),ncol(X)-2))
  colnames(X0) <- colnames(X)
  Z0 <- cbind(x=x0)
  vb <- row$engine=="LDVB"
  case <- list(y=y,X=X,p0=tau,beta_prior=row$prior,
      scale_model=exal_scale("log",Z=cbind(x),nodes=24,node_tol=.005,max_nodes=192),
      verbose=FALSE)
  if(row$prior!="ridge") case$beta_prior_controls <- list(tau0=.25,init_tau=1)
  if(vb) case <- c(case,list(n.samp=3L,max_iter=700L,tol=1e-5)) else
    case <- c(case,list(n.burn=60L,n.mcmc=120L))
  ans <- list(); manual <- list(); j <- -1L
  run <- function(w) {
    j <<- j+1L
    f <- do.call(if(vb) exalStaticLDVB else exalStaticMCMC,c(case,list(case_weights=w)))
    d <- f$diagnostics
    if(vb) {
      h <- f$qsiggam$gamma_mean;s <- f$qsiggam$sigma_mean
      m <- f$observation_scale$q$m;v <- f$observation_scale$q$V[1,1]
      rel <- function(u) exp(m*u+.5*v*u^2)
      ok <- f$converged && !d$grid_warning && !d$scale_stalled && !length(d$spd_repairs)
    } else {
      h <- mean(f$samp.gamma);s <- mean(f$samp.sigma)
      z <- as.numeric(f$observation_scale$draws)
      m <- mean(z)
      rel <- function(u)rowMeans(exp(outer(u,z)))
      ok <- TRUE
    }
    b <- if(vb) f$qbeta$m else colMeans(f$samp.beta)
    resid <- (y-drop(X%*%b))/rel(x)
    ord <- order(resid)
    c0 <- resid[ord[which(cumsum(w[ord])>=tau*sum(w))[1]]]
    raw <- drop(X0%*%b)
    manual[[j+1L]] <<- raw+rel(x0)*c0
    ans[[j+1L]] <<- data.frame(draw=j,shape=h,baseline_scale=s,log_scale_slope=m,
        ess=sum(w)^2/sum(w^2),correction=c0,eligible=ok,
        converged=if(vb)f$converged else NA,
        grid_warning=if(vb)d$grid_warning else NA,
        nodes=if(vb)d$nodes else NA,
        repairs=if(vb)length(d$spd_repairs) else NA,
        raw_low=raw[1],raw_mid=raw[2],raw_high=raw[3])
    if(!ok)stop("Flagged fit. Retained failed draw for review.")
    f
  }
  start <- proc.time()[3]
  set.seed(924000+k)
  fit <- tryCatch({
    base <- run(rep(1,n))
    cal <- exal_calibrate(base,"standardized")
    u <- exal_uncertainty(cal,B=row$B,weights=W,refit=run,newdata=X0,
                         future_scale=Z0,seed=81800+row$id)
    diff <- max(abs(do.call(rbind,manual)-rbind(u$summary$point,u$draws)))
    saveRDS(u,file.path(path,"result.rds"))
    stopifnot(diff<1e-8,max(abs(W-u$weights))<1e-10)
    diff
  },error=identity)
  if(length(ans)) write.csv(do.call(rbind,ans),file.path(path,"trace.csv"),row.names=FALSE)
  status <- cbind(row,data.frame(checked=max(0L,length(ans)-1L),ok=!inherits(fit,"error"),
    max_prediction_error=if(is.numeric(fit))fit else NA_real_,
    error=if(inherits(fit,"error"))conditionMessage(fit) else "",
    seconds=proc.time()[3]-start))
  write.csv(status,file.path(path,"status.csv"),row.names=FALSE)
  message("Task ",k," done, valid=",status$ok)
  status
}
r <- parallel::mclapply(seq_len(nrow(jobs)),task,mc.cores=cores,mc.preschedule=FALSE,mc.set.seed=FALSE)
stopifnot(all(vapply(r,is.data.frame,logical(1))))
write.csv(do.call(rbind,r),file.path(out,"summary.csv"),row.names=FALSE)
