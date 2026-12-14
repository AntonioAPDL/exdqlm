# Independently integrate the variational objective on small ridge fixtures.
# Usage: Rscript oracle_elbo.R output_dir [quick|standard|extended]
suppressPackageStartupMessages(library(exdqlm))
args <- commandArgs(TRUE)
dest <- if(length(args)) args[1] else "oracle"
mode <- if(length(args)>1) args[2] else "standard"
stopifnot(mode %in% c("quick","standard","extended"))
dir.create(dest,showWarnings=FALSE,recursive=TRUE)
save_table <- function(x,f) write.csv(x,file.path(dest,paste0(f,".csv")),row.names=FALSE)
# The stored variational masses live at Gauss-Legendre nodes. Independently
# recover the integration weights via Legendre recurrence on [-1,1].
glweights <- function(x,bounds) {
  n <- length(x)
  z <- 2*(x-mean(bounds))/diff(bounds)
  a <- rep(1,n)
  b <- z
  for(i in 2:n) {
    tmp <- ((2*i-1)*z*b-(i-1)*a)/i
    a <- b
    b <- tmp
  }
  stopifnot(max(abs(b))<1e-8)
  diff(bounds)*(1-z^2)/(n*a)^2
}
# Entire density on log coordinates, including the Jacobian. Sufficient
# range for these modest shape parameters, enlarged until tail log density
# is at least 60 nats below its peak even after +/-1 moment tilts.
gig <- function(k,chi,psi) {
  kernel <- function(z) k*z-(chi*exp(-z)+psi*exp(z))/2
  z0 <- optimize(kernel,c(-30,30),maximum=TRUE,tol=1e-11)$maximum
  mid <- kernel(z0)
  d <- 1
  while(any(kernel(z0+c(-d,d))+d>mid-60)) {
    d <- d*2
    stopifnot(d<256)
  }
  I <- function(f) integrate(function(z) exp(kernel(z)-mid)*f(z),z0-d,z0+d,
                             rel.tol=1e-10,abs.tol=1e-12)$value
  norm <- I(function(z) 1)
  c(E=I(exp)/norm,inv=I(function(z) exp(-z))/norm,
    log=I(identity)/norm,H=log(norm)+I(function(z) mid+z-kernel(z))/norm)
}
tn <- function(m,v) {
  norm <- integrate(function(z) dnorm(z,m,sqrt(v)),0,Inf)$value
  I <- function(f) integrate(function(z) dnorm(z,m,sqrt(v))*f(z),0,Inf,
                             rel.tol=1e-10,abs.tol=1e-12)$value/norm
  c(E=I(identity),squared=I(function(z) z^2),
    H=log(norm)-I(function(z) dnorm(z,m,sqrt(v),log=TRUE)))
}
logdet <- function(V) as.numeric(determinant(V,logarithm=TRUE)$modulus)
negkl <- function(m,V,a,P) {
  .5*(logdet(V)+logdet(P)+length(m)-sum(P*V)-sum((m-a)*(P%*%(m-a))))
}
oracle <- function(f,b0,V0,ig) {
  beta <- f$qbeta
  sm <- f$observation_scale
  tau <- f$p0
  W <- f$case_weights
  n <- length(W)
  e <- drop(f$y-f$X%*%beta$m)
  ee <- e^2+diag(f$X%*%beta$V%*%t(f$X))
  qv <- mapply(gig,.5,f$qv$chi,f$qv$psi)
  qh <- if(f$dqlm.ind) mapply(tn,rep(0,n),rep(1,n)) else mapply(tn,f$qs$mu,f$qs$tau2)
  local <- qv["H",]+qh["H",]+.5*log(2/pi)-.5*qh["squared",]
  total <- negkl(beta$m,beta$V,b0,solve(V0))+sum(W*local)
  if(sm$type=="affine") {
    d <- sm$q$affine$nodes
    w <- sm$q$affine$weights
    r <- 1+outer(sm$Z[,1],d)
    er <- drop(r%*%w)
    ir <- drop((1/r)%*%w)
    lr <- drop(log(r)%*%w)
    total <- total-sum(w*log(w*diff(sm$bounds)/glweights(d,sm$bounds)))
  } else if(sm$type=="log") {
    lr <- drop(sm$Z%*%sm$q$m)
    vr <- diag(sm$Z%*%sm$q$V%*%t(sm$Z))
    er <- exp(lr+vr/2)
    ir <- exp(-lr+vr/2)
    total <- total+negkl(sm$q$m,sm$q$V,sm$mean,sm$precision)
  } else {
    er <- if(sm$type=="known") sm$offset else rep(1,n)
    ir <- 1/er
    lr <- log(er)
  }
  grid <- f$qsiggam$structured$grid
  g <- grid$gamma
  if(!f$fix.gamma) {
    bd <- f$misc$bounds
    w <- numeric(length(g))
    w[g<0] <- glweights(g[g<0],c(bd[1],0))
    w[g>0] <- glweights(g[g>0],c(0,bd[2]))
    lp <- dcauchy(g,log=TRUE)-log(diff(pcauchy(bd)))
    keep <- grid$weight>0
    total <- total+sum(grid$weight[keep]*(lp[keep]-log(grid$weight[keep]/w[keep])))
  }
  v <- qv["E",]
  u <- qv["inv",]
  for(i in seq_along(g)) {
    if(grid$weight[i]==0) next
    if(f$fix.sigma) {
      s <- f$sig.init
      si <- 1/s
      ls <- log(s)
      sig <- 0
    } else {
      m <- gig(grid$k[i],grid$chi[i],grid$psi[i])
      s <- m["E"]
      si <- m["inv"]
      ls <- m["log"]
      sig <- m["H"]+ig[1]*log(ig[2])-lgamma(ig[1])-(ig[1]+1)*ls-ig[2]*si
    }
    mass <- 2*pnorm(-abs(g[i]))*exp(g[i]^2/2)
    p <- if(g[i]<0) 1-(1-tau)/mass else tau/mass
    A <- 1/p-1/(1-p)
    B <- 2*(1/p+1/(1-p))
    H <- g[i]/if(g[i]<0) p else (1-p)
    # Independent expected log normal observation and exponential latent density.
    residual <- si*ir*(ee*u-2*A*e+A^2*v)-2*H*qh["E",]*(e*u-A)+H^2*er*s*qh["squared",]*u
    obs <- -.5*(log(2*pi*B)+ls+lr+qv["log",]+residual/B)
    exp_latent <- -ls-lr-si*ir*v
    total <- total+grid$weight[i]*(sig+sum(W*(obs+exp_latent)))
  }
  stopifnot(max(abs(qv["inv",]-f$qv$E_inv_v),abs(qv["E",]-f$qv$E_v))<1e-6)
  if(!f$dqlm.ind) stopifnot(max(abs(qh["E",]-f$qs$E_s),abs(qh["squared",]-f$qs$E_s2))<1e-6)
  unname(total)
}
set.seed(101)
x <- seq(-1,1,length.out=8)
X <- cbind(1,x)
b0 <- c(-.2,.25)
V0 <- matrix(c(1,.2,.2,2),2)
ig <- c(2,1)
y <- .5+x+exp(.2*x)*rnorm(8)
spec <- list(exal_scale(nodes=16),exal_scale("known",offset=1+.3*x,nodes=16),
             exal_scale("affine",Z=cbind(x),support=c(-1,1),bounds=c(-.5,.6),nodes=16),
             exal_scale("log",Z=cbind(x,x^2),mean=c(-.2,.1),precision=V0,nodes=16))
ans <- list()
for(sm in spec) for(g in list(NULL,0,-.25,.55)) for(s in list(NULL,.7)) {
  fit <- exalStaticLDVB(y,X,.35,b0=b0,V0=V0,a_sigma=ig[1],b_sigma=ig[2],
                        fixed_gamma=g,fixed_sigma=s,scale_model=sm,
                        case_weights=seq(.35,1.4,length.out=8),tol=1e-8,n.samp=2,
                        gamma_bounds=c(-.38,1),verbose=FALSE)
  ref <- oracle(fit,b0,V0,ig)
  ans[[length(ans)+1]] <- data.frame(link=sm$type,gamma=if(is.null(g)) NA else g,
    sigma=if(is.null(s)) NA else s,ok=fit$converged,elbo=tail(fit$misc$elbo,1),independent=ref,
    gap=tail(fit$misc$elbo,1)-ref,min_increment=min(diff(fit$misc$elbo)))
}
a <- do.call(rbind,ans)
save_table(a,"elbo")
print(a)
stopifnot(max(abs(a$gap))<1e-6,min(a$min_increment)>-1e-7,all(a$ok))
