# Constant-scale adapters for synthetic verification only. No article data.
library(exdqlm)
set.seed(660)
y <- rnorm(48)
tau <- .35
X <- cbind(1, seq(-1,1,length.out=length(y)))
M <- polytrendMod(1,0,1)
out <- list()
for (al in c(TRUE,FALSE)) {
  sm <- exal_scale(nodes=48,node_tol=.001,max_nodes=1536)
  d <- list(y=y,p0=tau,model=M,df=1,dim.df=1,dqlm.ind=al,verbose=FALSE,
            scale_model=sm,evolution=matrix(.02))
  v <- do.call(exdqlmLDVB,c(d,list(n.samp=40,tol=1e-6,vb_control=list(max_iter=600))))
  stopifnot(v$converged,!v$diagnostics$grid_warning)
  m <- do.call(exdqlmMCMC,c(d,list(init.from.vb=TRUE,vb_init_fit=v,
            n.burn=30,n.mcmc=40,mh.proposal="collapsed_slice")))
  bad <- try(do.call(exdqlmMCMC,c(d,list(init.from.vb=TRUE,vb_init_fit=v,
                    vb_init_controls=list(max_iter=5)))),silent=TRUE)
  stopifnot(inherits(bad,"try-error"),grepl("Choose one",bad))
  for (fit in list(v,m)) {
    fc <- exdqlmForecast(length(y),3,fit,matrix(1),matrix(1),
            future_evolution=matrix(.02),return.draws=TRUE,joint_path=TRUE)
    q8 <- apply(fc$samp.fore,1,quantile,probs=tau,type=8,names=FALSE)
    q1 <- apply(fc$samp.fore,1,quantile,probs=tau,type=1,names=FALSE)
    stopifnot(all(fc$predictive_quantile==q1),all(is.finite(q8)),
      identical(dim(fit$samp.theta),c(1L,48L,40L)))
    print(c(al=al,vb=!is.null(fit$qsiggam),max_type_gap=max(abs(q8-q1))))
  }
  s <- list(y=y,X=X,p0=tau,al.ind=al,scale_model=sm,
            a_sigma=2.1,b_sigma=1.1,b0=c(0,0),V0=diag(2),verbose=FALSE)
  v <- do.call(exalStaticLDVB,c(s,list(n.samp=40,max_iter=600,tol=1e-6)))
  stopifnot(v$converged,!v$diagnostics$grid_warning)
  m <- do.call(exalStaticMCMC,c(s,list(init.from.vb=TRUE,vb_init_fit=v,
               n.burn=30,n.mcmc=40,mh.proposal="collapsed_slice")))
  stopifnot(all(is.finite(m$samp.beta)))
  b <- exal_quantile(v)
  for (method in c("raw","global","standardized","risk")) {
    z <- exal_calibrate(v,method=method)
    expect <- if(method=="raw") b else b+quantile(y-b,tau,type=1,names=FALSE)
    stopifnot(max(abs(predict(z)$corrected - expect))<1e-10, identical(b,exal_quantile(v)))
  }
}
print("Adapter smoke passed")
