# Rscript cpp_stress.R destination [quick|standard|extended] [max_iter]
# Nearly deterministic tests at extreme scales and quantile levels.
# No model-ranking claims are made from these short runs.
suppressPackageStartupMessages(library(exdqlm))
args <- commandArgs(TRUE)
dest <- if(length(args)) args[1] else "cpp"
mode <- if(length(args)>1) args[2] else "standard"
stopifnot(mode %in% c("quick","standard","extended"))
max_iter <- if(length(args)>2L) as.integer(args[3L]) else if(mode=="quick") 25L else 500L
dir.create(dest,showWarnings=FALSE,recursive=TRUE)
options(exdqlm.scale_backend="cpp")
stopifnot(exdqlm:::.scale_backend()=="cpp")
cases <- switch(mode,
  quick = data.frame(n=c(10,30),tau=c(.01,.99),unit=c(1e-3,1e3),gamma=c(-.8,.8)),
  standard = data.frame(n=c(10,30,50,80,100,120,200,500,1000,5000),
                        tau=c(.01,.025,.05,.1,.5,.9,.95,.975,.99,.5),
                        unit=c(1e-3,1e3,.1,10,1,1e3,1e-3,10,.1,1),
                        gamma=c(-.8,.8,.999,-.999,0,.9,-.9,.999,-.999,.2)),
  extended = expand.grid(n=c(10,100,500,5000),tau=c(.01,.05,.5,.95,.99),
                         unit=c(.001,1,1e3),gamma=c(-.999,0,.999)))
results <- list()
for(i in seq_len(nrow(cases))) {
  set.seed(199+i)
  d <- cases[i,]
  n <- d$n; tau <- d$tau; unit <- d$unit
  x <- seq(-1,1,length.out=n)
  X <- cbind(1,x); r <- exp(1.7*x)
  y <- unit*(1+2*x+r*(rnorm(n)-qnorm(tau)))
  g <- d$gamma*if(d$gamma>0) exdqlm:::U.fn(tau) else abs(exdqlm:::L.fn(tau))
  for(al in c(TRUE,FALSE)) {
    # Scale the design and prior together. U is an arbitrary unit of response.
    # Test both a fixed shape and the integrated shape grid.
    a <- exalStaticLDVB(y,X,tau,scale_model=exal_scale("known",offset=r,nodes=24),
                        al.ind=al,a_sigma=2,b_sigma=unit,V0=diag(4*unit^2,2),
                        max_iter=max_iter,n.samp=3,verbose=FALSE)
    b <- exalStaticMCMC(y,X,tau,scale_model=exal_scale("known",offset=r),
                        fixed_gamma=if(al) 0 else g, fixed_sigma=unit,
                        V0=diag(4*unit^2,2),n.burn=2,n.mcmc=5,verbose=FALSE)
    finite <- all(is.finite(c(a$misc$elbo,a$samp.beta,a$samp.gamma,a$samp.sigma,b$samp.beta,b$samp.sigma)))
    positive <- all(c(a$samp.sigma,a$qv$E_v,a$qv$E_inv_v,b$samp.v)>0)
    results[[length(results)+1]] <- data.frame(d,al,actual_gamma=if(al) 0 else g,
                     finite,positive,iter=a$iter,converged=a$converged)
  }
}
out <- do.call(rbind,results)
print(out)
write.csv(out,file.path(dest,"stress.csv"),row.names=FALSE)
stopifnot(all(out$finite),all(out$positive))
