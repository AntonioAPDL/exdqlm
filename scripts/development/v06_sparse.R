# Penalized QR in a separate sparse design, fixed penalty and no search.
library(exdqlm)
out <- commandArgs(TRUE)[1]
options(exdqlm.scale_backend="cpp")
sparsity <- expand.grid(d=c(20L,115L),p=c(.1,.5,.9),id=1:3)
run <- function(i) {
 cfg <- sparsity[i,]; n <- 100; d <- cfg$d; p <- cfg$p
 set.seed(871301+cfg$id+100*d)
 X <- cbind(1,matrix(rnorm(1100*d),1100)%*%chol(.6^abs(outer(1:d,1:d,"-"))))
 z <- cbind(sig=as.numeric(X[,2]>0))
 m <- drop(X[,1:4]%*%c(1,1.5,-1,.7))
 s <- 1+.5*z[,1]
 y <- m+s*rnorm(1100)
 j <- 1:n; Q <- X[-j,]
 truth <- m[-j]+s[-j]*qnorm(p)
 do.call(rbind,lapply(c("lassoQR","AL_ridge","exAL_ridge"),function(method) {
   st <- proc.time()[3]
   fit <- tryCatch({
     if(method=="lassoQR") {
       v <- quantreg::rq.fit.lasso(X[j,],y[j],tau=p,lambda=sqrt(n*p*(1-p)*log(d)))
       list(action=drop(Q%*%v$coefficients),ok=TRUE)
     } else {
       sm <- exal_scale("log",Z=z[j,,drop=FALSE],nodes=96)
       f <- exalStaticLDVB(y[j],X[j,],p,al.ind=method=="AL_ridge",scale_model=sm,
                          max_iter=350,tol=1e-5,n.samp=3,verbose=FALSE)
       list(action=exal_quantile(f,Q,z[-j,,drop=FALSE]),ok=f$converged && !f$diagnostics$grid_warning)
     }
   },error=identity)
   seconds <- proc.time()[3]-st
   ok <- !inherits(fit,"error") && fit$ok
   q <- if(ok)fit$action else NA_real_
   t <- (q-m[-j])/s[-j]
   risk <- s[-j]*(dnorm(t)+t*(pnorm(t)-p))
   data.frame(cfg,method,status=if(inherits(fit,"error"))conditionMessage(fit) else if(!ok)"failed convergence/grid" else "ok",
              loss=mean(risk),excess=mean(risk-s[-j]*dnorm(qnorm(p))),
              abs_pp=100*mean(abs(pnorm(t)-p)),mse=mean((q-truth)^2),seconds=seconds)
 }))
}
ans <- lapply(seq_len(nrow(sparsity)),function(i) {
  path <- file.path(out,paste0("sparse",i,".rds"))
  if(!file.exists(path))saveRDS(run(i),path)
  readRDS(path)
})
write.csv(do.call(rbind,ans),file.path(out,"sparse.csv"),row.names=FALSE)
