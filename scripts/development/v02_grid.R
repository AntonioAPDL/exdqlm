# Rscript scripts/development/v02_grid.R OUT
# Use the installed build unless sourcing from a developer's local harness.
library(exdqlm)
dest <- commandArgs(TRUE)[1]
dir.create(dest,recursive=TRUE,showWarnings=FALSE)
if (!exists("sample_truncnorm",mode="function"))
  sample_truncnorm <- getFromNamespace("sample_truncnorm","exdqlm")
for(fn in c(".exdqlm_pos_truncnorm_moments",".exdqlm_pos_truncnorm_entropy",
            ".exdqlm_ldvb_sample_gaussian",".scale_logf","cpp_scale_logf",
            ".scale_logI",".scale_logI_cpp"))
  if (!exists(fn,mode="function")) assign(fn,getFromNamespace(fn,"exdqlm"))
wc <- function(d,n) {
  # Preserve the exact double inputs for independent high-precision calculations.
  for(k in names(d)) if(is.double(d[[k]])) d[[k]] <- sprintf("%.17g",d[[k]])
  write.csv(d,file.path(dest,paste0(n,".csv")),row.names=FALSE)
}
err <- function(v,w) max(abs(v-w)/(1+abs(w)))
set.seed(59902)
rows <- list()
nodes <- list()
for (t in c(.001,.01,.05,.5,.95,.99,.999)) {
  b <- unname(get_gamma_bounds(t))
  for (g in c(0,-1e-9,1e-9,b*.5,b*.9999999)) {
    tag <- if(g==0) "AL" else if(any(abs(g/b)>.99999 & sign(g)==sign(b))) "edge" else "ordinary"
    lp <- c(-1,-5,-20,-100,-1000)
    maxerr <- 0
    for(unit in c(1e-8,1,1e8)) for(side in c(TRUE,FALSE)) {
      q <- qexal(lp,t,sigma=unit,gamma=g,lower.tail=side,log.p=TRUE)
      maxerr <- max(maxerr,err(pexal(q,t,sigma=unit,gamma=g,lower.tail=side,log.p=TRUE),lp))
    }
    # Rescale both half-lines by their own effective ranges. Internal density
    # evaluation is independent of the quadrature mesh and conditional CDF.
    L <- -qexal(-40,t,gamma=g,log.p=TRUE)
    U <- qexal(-40,t,gamma=g,log.p=TRUE,lower.tail=FALSE)
    norm <- function(a) integrate(function(v) abs(a)*dexal(a*v,t,gamma=g),
      0,1,rel.tol=1e-11,abs.tol=1e-12,subdivisions=1000L)$value
    mass <- norm(-L)+norm(U)
    # Monte Carlo comparison with several quantile thresholds.
    n <- 3000
    sample <- rexal(n,t,gamma=g)
    pp <- c(.1,.5,.9)
    cut <- qexal(pp,t,gamma=g)
    hit <- vapply(cut,function(x) mean(sample<=x),0.)
    z <- max(abs(hit-pp)*sqrt(n)/sqrt(pp*(1-pp)))
    x <- c(-L/10,0,U/10)
    d <- dexal(x,t,gamma=g,log=TRUE)
    r <- .scale_logf(x,1,g,t)
    cpp <- cpp_scale_logf(x,1,g,t)
    nodes[[length(nodes)+1]] <- data.frame(level=t,shape=g,kind=tag,x=x,log_density=d,
       lower=pexal(x,t,gamma=g,log.p=TRUE),upper=pexal(x,t,gamma=g,lower.tail=FALSE,log.p=TRUE))
    rows[[length(rows)+1]] <- data.frame(level=t,shape=g,kind=tag,abs_mass=abs(1-mass),
       inverse=maxerr,anchor=abs(pexal(0,t,gamma=g)-t),public_vs_R=err(d,r),
       kernel_vs_R=err(cpp,r),max_sampling_z=z)
  }
}
df <- do.call(rbind,rows)
wc(df,"distribution")
wc(do.call(rbind,nodes),"oracle_inputs")
print(aggregate(.~kind,df[-c(1,2)],max))
# Independent positive-excess integration.
a <- c(0,1,6.9,7,7.01,8,10,30,100,1e4,1e6)
m <- .exdqlm_pos_truncnorm_moments(-a,rep(1,length(a)))
h <- .exdqlm_pos_truncnorm_entropy(-a,rep(1,length(a)),total=FALSE)
ref <- t(vapply(a,function(k) {
  s <- max(1,k)
  I <- function(j) integrate(function(u) u^j*exp(-k*u/s-.5*(u/s)^2),0,Inf,rel.tol=1e-12)$value
  base <- I(0)
  first <- I(1)/base/s
  second <- I(2)/base/s^2
  c(first,second,log(base/s)+k*first+second/2)
},numeric(3)))
draw <- sample_truncnorm(20000L,length(a),-a,rep(1,length(a)))
tr <- data.frame(a=a,mean_rel=abs(m$mean/ref[,1]-1),second_rel=abs(m$second/ref[,2]-1),
       entropy_abs=abs(h-ref[,3]),sample_z=abs(colMeans(draw)-ref[,1])*sqrt(nrow(draw))/m$sd,
       zero=colSums(draw==0))
wc(tr,"truncated");print(tr)
C <- matrix(c(1,1,1,1),2)
G <- .exdqlm_ldvb_sample_gaussian(c(0,0),C,10000)
stopifnot(max(abs(G[,1]-G[,2]))<1e-12, max(abs(cov(G)-C))<.06)
gi <- expand.grid(k=c(-3,-500,-1000,-150000),chi=c(.01,2,2e4),psi=c(0,1e-13,.1,100))
gi$ref <- mapply(.scale_logI,gi$k,gi$chi,gi$psi)
gi$cpp <- mapply(.scale_logI_cpp,gi$k,gi$chi,gi$psi)
gi$rel <- abs(gi$cpp-gi$ref)/(1+abs(gi$ref))
wc(gi,"gig");print(max(gi$rel))
stopifnot(max(df$abs_mass,df$inverse,df$anchor)<1e-8,max(df$max_sampling_z)<6,
 max(subset(df,kind!="edge")[c("public_vs_R","kernel_vs_R")])<1e-9,
 max(gi$rel)<1e-9,max(tr$sample_z)<6,max(tr$mean_rel,tr$second_rel,tr$entropy_abs)<1e-8)
