# Replay completed tasks against the built-in package refit. The parent
# pilot uses an explicit fit callback, so this tests the two interfaces.
library(exdqlm)
a <- commandArgs(TRUE); dest <- a[1]; cores <- as.integer(a[2])
stopifnot(cores %in% 1:2)
options(exdqlm.scale_backend="cpp")
RNGkind("Mersenne-Twister","Inversion","Rejection")
jobs <- read.csv(file.path(dest,"summary.csv"))
read <- function(k,file)readRDS(file.path(dest,sprintf("task%02d",k),file))
for (i in c(2,4,6,7,8)) {
  x <- read(i,"inputs.rds");j <- if(i>6)1 else i-1
  y <- read(j,"inputs.rds")
  stopifnot(identical(x$y,y$y),identical(x$W,y$W[seq_len(nrow(x$W)),,drop=FALSE]))
}
one <- function(k) {
  row <- jobs[k,]
  x <- read(k,"inputs.rds")
  X0 <- matrix(0,3,ncol(x$X),dimnames=list(NULL,colnames(x$X)))
  X0[,1] <- 1;X0[,2] <- c(-.75,0,.75)
  Z0 <- cbind(x=X0[,2])
  args <- list(y=x$y,X=x$X,p0=.25,beta_prior=row$prior,case_weights=rep(1,70),
      scale_model=exal_scale("log",Z=cbind(x=x$X[,2]),nodes=24,node_tol=.005,max_nodes=192),
      verbose=FALSE)
  if(row$prior!="ridge") args$beta_prior_controls <- list(tau0=.25,init_tau=1)
  set.seed(924000+k)
  f <- if(row$engine=="LDVB") do.call(exalStaticLDVB,c(args,list(n.samp=3L,max_iter=700L,tol=1e-5))) else
    do.call(exalStaticMCMC,c(args,list(n.burn=60L,n.mcmc=120L)))
  if(!row$ok) {
    saveRDS(list(summary=f$beta_prior$summary,converged=f$converged,iterations=f$iter,
      grid_warning=f$diagnostics$grid_warning,scale_stalled=f$diagnostics$scale_stalled),
      file.path(dest,sprintf("task%02d",k),"base_failure.rds"))
    return(data.frame(job=k,refits=0,error=NA_real_,status="skipped failed task"))
  }
  manual <- read(k,"result.rds")
  direct <- exal_uncertainty(exal_calibrate(f,"standardized"),B=row$B,weights=x$W,
       newdata=X0,future_scale=Z0,seed=81800+row$id)
  stopifnot(identical(direct$replicate_seeds,manual$replicate_seeds))
  error <- max(abs(c(direct$draws-manual$draws,direct$shifts-manual$shifts,
                     direct$summary$point-manual$summary$point)))
  data.frame(job=k,refits=row$B,error,status=if(error<1e-9)"pass" else "review")
}
res <- parallel::mclapply(seq_len(nrow(jobs)),one,mc.cores=cores,mc.preschedule=FALSE,mc.set.seed=FALSE)
stopifnot(all(vapply(res,is.data.frame,logical(1))))
write.csv(do.call(rbind,res),file.path(dest,"built_in_parity.csv"),row.names=FALSE)
