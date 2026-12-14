# Read only the independent GIG/TN/Legendre reference functions.
library(exdqlm)
out <- commandArgs(TRUE)[1]
dir.create(out,recursive=TRUE,showWarnings=FALSE)
here <- dirname(normalizePath(sub("^--file=","",grep("^--file=",commandArgs(),value=TRUE)[1])))
src <- readLines(file.path(here,"oracle_elbo.R"))
eval(parse(text=src[grep("^glweights <-",src):(grep("^set.seed",src)[1]-1)]))
# Compute the prior+entropy contribution from Gaussian covariance and log
# scales, integrating all nonlinear expectations by adaptive quadrature.
normalH <- function(V) (nrow(V)*(1+log(2*pi))+logdet(V))/2
sparse <- function(f) {
  b2 <- f$qbeta$m^2 + diag(f$qbeta$V)
  a <- f$beta_prior; s <- a$state; ctl <- a$controls
  stopifnot(!ctl$shrink_intercept,length(b2)==2)
  base <- normalH(f$qbeta$V)+dnorm(sqrt(b2[1]),0,1/sqrt(ctl$intercept_prec),log=TRUE)
  fix <- !is.null(ctl$zeta2_fixed)
  if(a$type=="rhs_ns") {
    # Work with gamma-distributed reciprocal variances, including both normal factors.
    mom <- function(n,j=1) {
      shape <- s[[paste0("a_",n)]][j]
      rate <- s[[paste0("b_",n)]][j]
      list(u=shape/rate,l=digamma(shape)-log(rate),
           h=shape+log(rate)+lgamma(shape)-(1+shape)*digamma(shape))
    }
    el <- function(x,shape,lograte,rate)
      shape*lograte-lgamma(shape)+(shape+1)*x$l-rate*x$u+x$h
    pair <- function(x,aux,t) el(x,.5,aux$l,aux$u)+el(aux,.5,log(1/t^2),1/t^2)
    l <- mom("lambda",2); t <- mom("tau")
    term <- pair(l,mom("nu",2),1)+pair(t,mom("xi"),ctl$tau0)
    if(fix) z <- list(l=-log(ctl$zeta2_fixed),u=1/ctl$zeta2_fixed) else {
      z <- mom("zeta")
      term <- term + el(z,ctl$a_zeta,log(ctl$b_zeta),ctl$b_zeta)
    }
    return(base+term-log(2*pi)+(l$l+t$l+z$l-b2[2]*(l$u*t$u+z$u))/2)
  }
  idx <- c(2,3,if(!fix)4)
  m <- c(s$eta_lambda_hat,s$eta_tau_hat,s$eta_c_hat)[idx]
  V <- s$Sigma_full[idx,idx,drop=FALSE]
  val <- function(m,V) {
    # X=(log lambda, log tau, log slab variance)
    if(fix){m <- c(m,log(ctl$zeta2_fixed));V <- rbind(cbind(V,0),0)}
    E <- function(v,fn) {
      mu <- sum(m*v); sd <- sqrt(drop(crossprod(v,V%*%v)))
      if(sd==0) return(fn(mu))
      integrate(function(t) dnorm(t)*fn(mu+sd*t),-12,12,rel.tol=1e-11,abs.tol=1e-12)$value
    }
    hc <- function(t,r) log(2)+dcauchy(exp(t),scale=r,log=TRUE)+t
    prior <- E(c(1,0,0),function(x)hc(x,1))+E(c(0,1,0),function(x)hc(x,ctl$tau0))
    if(!fix) prior <- prior+E(c(0,0,1),function(x)
      dgamma(exp(-x),ctl$nu/2,rate=ctl$nu*ctl$s2/2,log=TRUE)-x)
    logprec <- E(c(-2,-2,1),function(x)log1p(exp(x)))-m[3]
    inv <- E(c(-2,-2,0),exp)+E(c(0,0,-1),exp)
    prior+(logprec-log(2*pi)-b2[2]*inv)/2
  }
  if(ctl$rhs_vb %in% c("gaussian","product_gaussian")) return(base+normalH(V)+val(m,V))
  zero <- V*0
  h <- numDeriv::hessian(function(x)val(x,zero),m)
  base+normalH(V)+val(m,zero)+sum(h*V)/2
}
set.seed(9081)
x <- seq(-1,1,length.out=14)
X <- cbind(1,x)
y <- .5+2*x+exp(.3*x)*rnorm(14)
rows <- list()
families <- c("rhs_ns","gaussian","proxy")
if ("product" %in% commandArgs(TRUE)[-1]) families <- c(families,"product_gaussian")
for (family in families) for (fixed in c(TRUE,FALSE))
  for (weighted in c(FALSE,TRUE)) for (al in c(FALSE,TRUE)) {
    spec <- exal_scale("log",Z=cbind(x),nodes=20)
    ctl <- list(tau0=.8,freeze_tau_iters=0,zeta2_fixed=if(fixed)1.5,warn_on_collapse=FALSE)
    if(family %in% c("gaussian","product_gaussian")) ctl$rhs_vb <- family
    f <- exalStaticLDVB(y,X,.35,al.ind=al,scale_model=spec,
       beta_prior=if(family=="rhs_ns") family else "rhs",beta_prior_controls=ctl,
       case_weights=if(weighted)seq(.3,1.7,length.out=14),a_sigma=2,b_sigma=1,
       gamma_bounds=c(-.38,1),n.samp=2,max_iter=120,tol=1e-6,verbose=FALSE)
    # Remove a dummy ridge contribution before adding the sparse prior.
    ref <- oracle(f,c(0,0),diag(2),c(2,1))-negkl(f$qbeta$m,f$qbeta$V,c(0,0),diag(2))+sparse(f)
    last <- tail(f$misc$elbo,1)
    rows[[length(rows)+1]] <- data.frame(family,al,fixed,weighted,iter=f$iter,
      convergence=f$converged,objective=f$diagnostics$objective,reported=last,reference=ref,
      gap=last-ref,minimum_change=min(diff(f$misc$elbo)))
    write.csv(do.call(rbind,rows),file.path(out,"sparse_elbo.csv"),row.names=FALSE)
  }
z <- do.call(rbind,rows)
print(aggregate(abs(gap)~family,z,max))
stopifnot(nrow(z)==8*length(families),all(is.finite(z$gap)),all(z$objective[z$family=="proxy"]=="proxy"))
