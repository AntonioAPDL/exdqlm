# Matched sizes and RNG from v10_profile.R with a larger shape budget.
library(exdqlm)
args <- commandArgs(TRUE)
out <- args[1]
n <- as.integer(args[2])
options(exdqlm.scale_backend="cpp")
set.seed(n+29781)
x <- seq(-1,1,length.out=n); X <- cbind(1,x); y <- .2+x+exp(.4*x)*rnorm(n)
res <- list()
for(k in c(48,192,384,768,1536,3072)) {
  t <- system.time(f <- exalStaticLDVB(y,X,.3,scale_model=exal_scale("log",cbind(x),nodes=k),
                                n.samp=8,max_iter=400,tol=1e-5,verbose=FALSE))
  q <- f$qsiggam$structured$grid
  m <- sum(q$gamma*q$weight)
  s <- sqrt(sum(q$weight*(q$gamma-m)^2))
  b <- f$qbeta$m
  z <- data.frame(n,k,wall=as.numeric(t[3]),iter=f$iter,converged=f$converged,
    flagged=f$diagnostics$grid_warning,ess=f$diagnostics$shape_node_ess,
    g=m,sd=s,intercept=b[1],slope=b[2])
  res[[length(res)+1]] <- z
  write.csv(do.call(rbind,res),file.path(out,paste0("grids",n,".csv")),row.names=FALSE)
  if(k>192 && f$converged && !z$flagged && !prev$flagged &&
     abs(log(s/prev$sd))<.001 && abs(m-prev$g)<.001*s) break
  prev <- z
}
