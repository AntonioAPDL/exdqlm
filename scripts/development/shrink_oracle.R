# Rscript shrink_oracle.R output_dir [quick|standard|extended]
# Scalar posterior oracle for normalized and pseudo-observation horseshoes.
# Fixed Gaussian slab variance, AL median with known scale, intercept shrunk.
suppressPackageStartupMessages(library(exdqlm))
args <- commandArgs(TRUE)
out <- if(length(args)) args[1] else "shrink"
mode <- if(length(args)>1) args[2] else "standard"
dir.create(out,recursive=TRUE,showWarnings=FALSE)
options(exdqlm.scale_backend="R")
y <- c(-.1,.4,.7,.9,1.1,1.5)
tau <- .5
sigma <- .5
tau0 <- .5
slab <- 1
# The local and global half-Cauchy angles are independent uniforms.
# Gauss-Legendre integration in their quantile coordinates.
oracle <- function(prior,K) {
  j <- seq_len(K-1)
  A <- matrix(0,K,K)
  A[cbind(j,j+1)] <- j/sqrt(4*j*j-1)
  gh <- eigen(A+t(A),symmetric=TRUE)
  a <- tan(pi*(1+gh$values)/4)
  w <- as.numeric(tcrossprod(gh$vectors[1,]^2))
  if(prior=="ridge") {
    v <- slab
    w <- 1
  } else {
    s <- as.numeric(tcrossprod(a)*tau0)^2
    v <- 1/(1/s+1/slab)
    if(prior=="rhs_ns") w <- w*dnorm(0,sd=sqrt(s+slab))
  }
  # On each interval of beta the log likelihood is affine. Exponential
  # tilting of a centered normal yields a truncated normal with shift m.
  sd <- sqrt(v)
  bounds <- c(-Inf,sort(y),Inf)
  z <- first <- second <- 0
  left <- c(0,cumsum(sort(y)))
  for(k in 0:length(y)) {
    m <- v*(length(y)*tau-k)/sigma
    b <- w*exp((left[k+1]-tau*sum(y))/sigma+m^2/(2*v))
    l <- bounds[k+1]
    u <- bounds[k+2]
    zl <- (l-m)/sd
    zu <- (u-m)/sd
    mass <- ifelse(zl>0,pnorm(-zl)-pnorm(-zu),pnorm(zu)-pnorm(zl))
    d <- function(x) if(is.finite(x)) (x+m)*dnorm((x-m)/sd) else 0
    z <- z + sum(b*mass)
    first <- first + sum(b*(m*mass+sd*(dnorm(zl)-dnorm(zu))))
    second <- second + sum(b*((m^2+v)*mass+sd*(d(l)-d(u))))
  }
  c(mean=first/z,sd=sqrt(second/z-(first/z)^2))
}
m <- switch(mode,quick=500L,standard=4000L,extended=15000L)
stopifnot(length(m)==1L)
one <- function(prior) {
  ref <- oracle(prior,96)
  check <- oracle(prior,160)
  stopifnot(max(abs(ref-check))<2e-6)
  controls <- if(prior!="ridge")
    list(shrink_intercept=TRUE,tau0=tau0,zeta2_fixed=slab,freeze_tau_iters=0)
  a <- list(y=y,X=matrix(1,length(y)),p0=tau,al.ind=TRUE,fixed_sigma=sigma,
            beta_prior=prior,beta_prior_controls=controls,verbose=FALSE)
  if(prior=="ridge") a$V0 <- matrix(slab)
  x <- do.call(exalStaticMCMC,c(a,list(n.burn=500,n.mcmc=m)))$samp.beta
  b <- colMeans(matrix(x,50L))
  se <- sd(b)/sqrt(length(b))
  data.frame(prior,grid_mean=ref[[1]],grid_sd=ref[[2]],draw_mean=mean(x),
             draw_sd=sd(x),batch_se=se,z=(mean(x)-ref[[1]])/se,
             grid_change=max(abs(ref-check)))
}
set.seed(4201)
tab <- do.call(rbind,lapply(c("ridge","rhs","rhs_ns"),one))
write.csv(tab,file.path(out,"shrink_oracle.csv"),row.names=FALSE)
print(tab)
if(mode!="quick") stopifnot(max(abs(tab$z))<5)
