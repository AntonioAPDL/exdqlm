# Rscript v08_verify.R OUTPUT SCENARIO [MCMC draws]
library(exdqlm)
a <- commandArgs(TRUE); dest <- file.path(a[1],a[2]); N <- if(length(a)>2)as.integer(a[3]) else 8000L
z <- readRDS(file.path(dest,"fixture.rds"))
n <- nrow(z$X)/2
options(exdqlm.scale_backend="cpp")
set.seed(740451)
combine <- function(i,kind) {
  # i=1 unit fit, 2..J paired, J+1..2J-1 fixed-design.
  J <- ncol(z$W)
  w <- if(i<=J) z$W[,i] else z$fixed[,i-J+1L]
  args <- list(y=z$y,X=z$X,p0=z$tau,al.ind=TRUE,b0=c(0,0),V0=diag(4,2),
               scale_model=exal_scale("known",offset=rep(z$s,each=n)),
               case_weights=w,fixed_sigma=1,verbose=FALSE)
  q <- function(k)vapply(z$f,function(f)f[i,k],numeric(1))
  vb <- do.call(exalStaticLDVB,c(args,list(n.samp=3,max_iter=6000,tol=1e-10)))
  stopifnot(vb$converged)
  data <- lapply(1:2,function(g){
    idx <- (g-1)*n+seq_len(n)
    y <- z$y[idx];m <- w[idx];tau <- z$tau
    l <- function(x) vapply(x,function(b) {
      r <- y-b
      -b*b/8-sum(m*r*(tau-(r<0)))/z$s[g]
    },numeric(1))
    peak <- max(l(c(0,y)))
    cuts <- c(-Inf,y,Inf)
    I <- function(j) sum(mapply(function(lo,hi)
      integrate(function(x)x^j*exp(l(x)-peak),lo,hi,abs.tol=1e-12,rel.tol=1e-9)$value,
      head(cuts,-1),tail(cuts,-1)))
    A <- I(0);p <- I(1)/A;sd <- sqrt(I(2)/A-p*p)
    c(mean=p,sd=sd)
  })
  ref <- do.call(rbind,data)
  d <- data.frame(kind=kind,row=i,group=1:2,total_mass=q("mass"),
    exact=q("post"),reference=ref[,"mean"],postSD=ref[,"sd"],
    vb=q("vb"),package_vb=as.numeric(vb$qbeta$m),V=q("V"),
    package_V=diag(vb$qbeta$V),vb_iter=vb$iter)
  print(d)
  stopifnot(max(abs(d$vb-d$package_vb))<1e-6,max(abs(d$V-d$package_V))<1e-6,
            max(abs(d$exact-d$reference))<1e-8)
  if(N>0){
    f <- do.call(exalStaticMCMC,c(args,list(n.mcmc=N,n.burn=1000)))
    v <- f$samp.beta
    d$mcmc <- colMeans(v)
    d$mcmc_sd <- apply(v,2,sd)
    d$ess <- as.numeric(coda::effectiveSize(v))
    d$mcse <- d$mcmc_sd/sqrt(d$ess)
    d$z <- (d$mcmc-d$exact)/d$mcse
    d$kernel <- f$diagnostics$kernel
  }
  d
}
r <- list()
for(i in 1:3) {
  r[[i]] <- combine(c(1,2,ncol(z$W)+1)[i],c("unit","paired","stratified")[i])
  write.csv(do.call(rbind,r),file.path(dest,"checks.csv"),row.names=FALSE)
}
print(do.call(rbind,r))
