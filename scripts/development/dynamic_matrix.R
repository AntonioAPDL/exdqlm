# Exercise every dynamic scale/family/engine pair with a trend plus seasonality
# and one transfer input. The intentionally short chains are smoke tests.
library(exdqlm)
args <- commandArgs(TRUE)
out <- if(length(args)) args[1] else "results/dynamic"
dir.create(out,recursive=TRUE,showWarnings=FALSE)
options(exdqlm.scale_backend="cpp")
stopifnot(identical(getFromNamespace(".scale_backend","exdqlm")(),"cpp"))
n <- 18L
set.seed(2436)
x <- sin(2*pi*(1:n)/6)
y <- .1*(1:n)+.3*x+exp(.4*x)*rnorm(n)
y[4:7] <- NA
model <- polytrendMod(2,c(0,0),diag(2))+seasMod(6,1,C0=diag(2))
cfg <- expand.grid(engine=c("MCMC","LDVB"),al=c(TRUE,FALSE),
                   scale=c("constant","known","log","affine"),
                   fixed=c(TRUE,FALSE),stringsAsFactors=FALSE)
run <- function(j) {
  set.seed(832+j)
  a <- cfg[j,]
  sm <- switch(a$scale,constant=exal_scale(nodes=12),known=exal_scale("known",offset=exp(.4*x),nodes=12),
               log=exal_scale("log",Z=matrix(x),nodes=12),
               affine=exal_scale("affine",Z=matrix(x),support=c(-1,1),bounds=c(-.8,.8),nodes=12))
  new <- switch(a$scale,constant=NULL,known=exp(.4*x[1:2]),log=matrix(x[1:2]),affine=matrix(x[1:2]))
  Q <- if(a$fixed) diag(c(.01,.001,.003,.003,.002,.001))
  args <- list(y=y,p0=.3,model=model,X=matrix(x),df=if(a$fixed) c(1,1) else c(.94,.97),
               dim.df=c(2,2),lam=.7,tf.df=if(a$fixed) 1 else .95,
               scale_model=sm,evolution=Q,dqlm.ind=a$al,verbose=FALSE)
  fit <- if(a$engine=="MCMC") do.call(exdqlmTransferMCMC,
    c(args,list(n.mcmc=6,n.burn=3,init.from.vb=FALSE,mcmc_control=list(thin=2)))) else
    do.call(exdqlmTransferLDVB,c(args,list(n.samp=6,vb_control=list(max_iter=12))))
  ff <- fit$model$FF[,1:2]
  gg <- fit$model$GG[,,1:2,drop=FALSE]
  fc <- predict(fit,n,2,ff,gg,future_evolution=Q,future_scale=new,return.draws=TRUE,
                joint_path=TRUE,predictive_method="mixture",seed=715)
  stopifnot(all(is.finite(fit$samp.theta)),all(is.finite(fc$samp.fore)),
            all(is.finite(fc$predictive_quantile)),all(dim(fit$samp.theta)==c(6,n,6)),
            identical(fit$observed,!is.na(y)))
  data.frame(a,backend=fit$diagnostics$state_backend,n_observed=sum(fit$observed),
             pred1=fc$predictive_quantile[1],pred2=fc$predictive_quantile[2])
}
res <- do.call(rbind,lapply(seq_len(nrow(cfg)),run))
write.csv(res,file.path(out,"dynamic_matrix.csv"),row.names=FALSE)
print(table(res$scale,res$engine))
