# Rscript shrinkage.R output_dir [quick|standard|extended|verify] [workers] [R|cpp|auto]
# Sparse recovery stress tests. The held-out design is independent of training.
# Fixed relative targets for the Gaussian median. MCMC is a short stress probe.
suppressPackageStartupMessages(library(exdqlm))
args <- commandArgs(TRUE)
options(exdqlm.scale_backend=if(length(args)>3) args[4] else "R")
out <- if(length(args)) args[1] else "shrink"
mode <- if(length(args)>1) args[2] else "standard"
workers <- if(length(args)>2) as.integer(args[3]) else 1L
dir.create(out,recursive=TRUE,showWarnings=FALSE)
stopifnot(mode %in% c("quick","standard","extended","verify"))
sc <- data.frame(n=c(200,100,100,50), p=c(10,20,50,100), rho=c(0,.5,.9,.75))
if(mode=="quick") sc <- sc[1,,drop=FALSE]
plan <- expand.grid(scenario=seq_len(nrow(sc)),hetero=c(FALSE,TRUE),
                    replicate=seq_len(if(mode=="extended") 5L else 1L))
if(mode=="verify") plan <- plan[plan$scenario==2,,drop=FALSE]
chains <- switch(mode,quick=20L,standard=150L,extended=1000L)
run <- function(i) {
  j <- plan$scenario[i]
  set.seed(71700+100*j+plan$replicate[i])
  n <- sc$n[j]
  p <- sc$p[j]
  R <- chol(sc$rho[j]^abs(outer(2:p,2:p,"-")))
  draw <- function(m) cbind(1,matrix(rnorm(m*(p-1)),m)%*%R)
  X <- draw(n)
  T <- draw(1000)
  b <- c(1,2,-1.5,rep(0,p-3))
  hetero <- plan$hetero[i]
  z <- seq(-1,1,length.out=n)
  y <- drop(X%*%b) + exp(hetero*.5*z)*rnorm(n)
  sm <- if(hetero) exal_scale("log",Z=cbind(z),nodes=32) else exal_scale(nodes=32)
  fitone <- function(al,prior,vb,start=1) {
    set.seed(271000 + 1000*i + 100*al + 10*match(prior,c("rhs","rhs_gaussian","ridge","rhs_ns")) + vb)
    ctl <- if(prior=="ridge") NULL else list(tau0=.25,init_tau=start,warn_on_collapse=FALSE)
    if(prior=="rhs_gaussian") ctl$rhs_vb <- "gaussian"
    a <- list(y=y,X=X,p0=.5,al.ind=al,scale_model=sm,
        beta_prior=if(prior=="rhs_gaussian") "rhs" else prior,
        beta_prior_controls=ctl,verbose=FALSE)
    if(prior=="ridge") a$V0 <- diag(c(1e6,rep(4,p-1)))
    tm <- proc.time()[3]
    f <- tryCatch(if(vb) do.call(exalStaticLDVB,c(a,list(n.samp=4,max_iter=if(mode=="quick") 100L else 350L))) else
        do.call(exalStaticMCMC,c(a,list(n.burn=max(chains,60L),n.mcmc=chains))),error=identity)
    res <- data.frame(plan[i,],n,p,rho=sc$rho[j],al,prior,vb,start,time=unname(proc.time()[3]-tm),
      converged=NA,iter=NA,tau=NA,collapse=NA,beta1=NA,beta2=NA,rmse=NA,noise_rms=NA,min_active_ess=NA,error="")
    if(inherits(f,"error")) {res$error <- conditionMessage(f); return(res)}
    if(vb) {
      bh <- f$qbeta$m
      res$converged <- f$converged
      res$iter <- f$iter
    } else {
      bh <- colMeans(f$samp.beta)
      res$min_active_ess <- min(coda::effectiveSize(f$samp.beta[,2:3]))
    }
    res$beta1 <- bh[2]
    res$beta2 <- bh[3]
    res$rmse <- sqrt(mean((T%*%(bh-b))^2))
    res$noise_rms <- sqrt(mean(bh[4:p]^2))
    if(prior!="ridge") {
      res$tau <- if(vb) f$beta_prior$summary$tau else median(f$samp.tau)
      res$collapse <- f$beta_prior$summary$collapse_flag
    }
    res
  }
  ans <- list()
  for(al in c(TRUE,FALSE)) for(pr in c("ridge","rhs","rhs_gaussian","rhs_ns")) {
    if(mode=="verify" && !pr %in% c("rhs","rhs_gaussian")) next
    ans[[length(ans)+1]] <- fitone(al,pr,TRUE)
    if(mode=="verify") next
    if(pr!="rhs_gaussian") ans[[length(ans)+1]] <- fitone(al,pr,FALSE)
    if(j==4 && !al && pr!="ridge") ans[[length(ans)+1]] <- fitone(al,pr,TRUE,start=.1)
  }
  message("Finished sparse cell ", i, " of ", nrow(plan))
  do.call(rbind,ans)
}
# Start the largest problems first to reduce idle time. Return rows in plan order.
jobs <- order(-plan$scenario,-as.integer(plan$hetero))
result <- parallel::mclapply(jobs,run,mc.cores=workers,mc.preschedule=FALSE)[order(jobs)]
stopifnot(all(vapply(result,is.data.frame,logical(1))))
x <- do.call(rbind,result)
write.csv(x,file.path(out,if(mode=="verify") "verify.csv" else "shrinkage.csv"),row.names=FALSE)
if(mode=="verify") stopifnot(!any(x$converged & x$collapse))
print(with(x,table(vb,prior,converged,useNA="ifany")))
print(aggregate(rmse~prior+vb,subset(x,start==1),mean))
stopifnot(!any(nzchar(x$error)),all(is.finite(x$rmse)))
