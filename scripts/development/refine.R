# Target the 1000-observation counterexample in oracle_quadrature.R.
library(exdqlm)
out <- commandArgs(TRUE)[1]
dir.create(out,recursive=TRUE,showWarnings=FALSE)
set.seed(747)
n <- 1000; x <- seq(-1,1,length.out=n)
p <- .05/(2*pnorm(-.8)*exp(.8^2/2))
r <- 1+.4*x
y <- 1+2*x+.25*r*(rexp(n,p)-rexp(n,1-p)+.8/(1-p)*abs(rnorm(n)))
run <- function(k,adaptive=FALSE) {
  f <- exalStaticLDVB(y,cbind(1,x),.05,fixed_sigma=.25,
    scale_model=exal_scale("known",offset=r,nodes=k,node_tol=if(adaptive) .001 else NULL,
                            max_nodes=768),
    b0=c(1,2),V0=diag(2),n.samp=2,verbose=FALSE,tol=1e-7,max_iter=500)
  z <- f$qsiggam$structured$grid
  g <- sum(z$weight*z$gamma)
  if (adaptive) write.csv(f$diagnostics$refinement,file.path(out,"refinement.csv"),row.names=FALSE)
  data.frame(initial=k,final=f$diagnostics$nodes,adaptive=adaptive,converged=f$converged,
             flagged=f$diagnostics$grid_warning,ess=f$diagnostics$shape_node_ess,
             mean=g,sd=sqrt(sum(z$weight*(z$gamma-g)^2)),seconds=f$run.time)
}
d <- rbind(run(48),run(48,TRUE),run(640))
print(d)
write.csv(d,file.path(out,"resolution.csv"),row.names=FALSE)
