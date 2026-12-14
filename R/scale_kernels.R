# Shifted log normal tail for the conditional convolution. Use the Mills
# expansion only where direct subtraction of x^2 / 2 loses precision.
.scale_tail <- function(x) {
  out <- numeric(length(x))
  j <- x>=30
  if(any(j)) {
    a <- (1/x[j])^2
    out[j] <- -.5*log(2*pi)-log(x[j])+
      log1p(a*(-1+a*(3+a*(-15+a*(105+a*(-945+10395*a))))))
  }
  if(any(!j)) out[!j] <- stats::pnorm(-x[!j],log.p=TRUE)+.5*x[!j]^2
  out
}

.scale_abc <- function(g,tau) {
  p <- (g<0)+(tau-(g<0))*exp(-log(2)-stats::pnorm(-abs(g),log.p=TRUE)-g^2/2)
  stopifnot(all(p>0 & p<1))
  list(A=(1-2*p)/(p*(1-p)),B=2/(p*(1-p)),H=g/ifelse(g<0,p,1-p),p=p)
}
.scale_normw <- function(l) { w <- exp(l-max(l)); w/sum(w) }
.scale_wq <- function(x,w,tau) {
  stopifnot(length(x)==length(w),all(is.finite(x)),all(is.finite(w)),all(w>=0),sum(w)>0,tau>0,tau<1)
  j <- order(x); x[j[which(cumsum(w[j])>=tau*sum(w))[1]]]
}
.scale_logf <- function(e,t,g,tau) {
  if(g==0) return(log(tau)+log1p(-tau)-log(t)-e/t*(tau-(e<0)))
  z <- e/t*sign(g)
  gamma <- abs(g)
  lp <- log(if(g<0) 1-tau else tau)-log(2)-.scale_tail(gamma)
  if(lp>=0) stop("Shape outside exAL support")
  p <- exp(lp); q <- -expm1(lp); h <- gamma/q; b <- p*h
  l <- q*pmin(z,0)+.scale_tail(gamma)
  j <- z>0
  if(any(j)) {
    w <- z[j]/h
    a <- .scale_tail(w+gamma)-.5*w^2
    small <- w<=b
    v <- diff <- numeric(length(w))
    if(any(small)) {
      v[small] <- .scale_tail(b-w[small])-.5*w[small]^2
      diff[small] <- .scale_tail(b)-p*z[j][small]-v[small]
    }
    if(any(!small)) {
      u <- stats::pnorm(w[!small]-b,log.p=TRUE)
      v[!small] <- .5*b^2-p*z[j][!small]+u
      diff[!small] <- stats::pnorm(-b,log.p=TRUE)-u
    }
    v <- v+log(-expm1(pmin(0,diff)))
    l[j] <- pmax(a,v)+log1p(exp(-abs(a-v)))
  }
  log(2)+lp+log(q)-log(t)+l
}
# k negative. Integrate on centered log scale when high orders overflow.
.scale_logI <- function(k,x,y) .exal_gig_log_integral(k,x,y)
# Exact rejection on log scale. Flat envelope between mode +/- curvature sd,
# tangent tails on both sides.
.scale_drawS <- function(k,x,y) {
  if(y==0) return(1/stats::rgamma(1,-k,x/2))
  b <- sqrt(k*k+x*y); u <- x/(b-k); h <- 1/sqrt(b)
  L <- function(d) k*d-x/(2*u)*expm1(-d)-y*u/2*expm1(d)
  a <- c(-h,h); slope <- k+x/(2*u)*exp(-a)-y*u/2*exp(a)
  repeat {
    j <- sample.int(3,1,prob=c(exp(L(a))/abs(slope),2*h))
    if(j==3){d <- stats::runif(1,-h,h); top <- 0} else {
      d <- a[j]-stats::rexp(1)/slope[j]; top <- L(a[j])+slope[j]*(d-a[j])
    }
    if(-stats::rexp(1)<=L(d)-top) return(u*exp(d))
  }
}
.scale_six <- function(e,e2,u,v,h,h2,rm,rp,W)
  colSums(W*cbind(rm*u*e2,rm*e,rm*v,h*u*e,h,rp*h2*u))
.scale_terms <- function(g,tau,S,N,ig,lp) {
  a <- .scale_abc(g,tau); A <- a$A; B <- a$B; H <- a$H
  k <- -ig[1]-1.5*N
  x <- 2*(ig[2]+S[3])+(S[1]-2*A*S[2]+A*A*S[3])/B
  y <- H*H*S[6]/B
  list(k=k,x=x,y=y,l=lp-N/2*log(B)+H/B*(S[4]-A*S[5]))
}
.scale_drawV <- function(x,y) {
  # reciprocal inverse Gaussian, rationalized small root
  z <- stats::rnorm(length(x))^2
  r <- (sqrt(z)+sqrt(z+4*sqrt(x)*sqrt(y)))^2/(4*y)
  ratio <- sqrt(x)/sqrt(y)/r
  out <- ifelse(stats::runif(length(x))<=1/(1+ratio),r,r*ratio*ratio)
  if(any(!is.finite(out) | out<=0)) stop("Invalid latent GIG draw")
  out
}
.scale_ratio <- function(d,Z,link,offset) switch(link,fixed=offset,log=exp(drop(Z%*%d)),affine=1+drop(Z%*%d))
.scale_sl <- function(x,f,w,lower=-Inf,upper=Inf){
  if(x<lower || x>upper) stop("Slice start outside support")
  h <- f(x)-stats::rexp(1); stopifnot(is.finite(h))
  if(length(w)!=1L || !is.finite(w) || w<=0) stop("Invalid slice width")
  a <- x-stats::runif(1)*w; b <- a+w
  if(!is.finite(a) || !is.finite(b) || a>=b)
    stop("Slice width incompatible with starting value")
  while(a>lower && f(a)>h) a <- a-w
  while(b<upper && f(b)>h) b <- b+w
  a <- max(a,lower); b <- min(b,upper)
  repeat {
    u <- stats::runif(1,a,b)
    if(f(u)>=h) return(u)
    if(u<x) a <- u else b <- u
  }
}

# Keep deterministic R implementations for diagnostics and source-only use.
# Automatic fallback only covers absent native entry points. Numerical errors
# are reported to the caller and never retried under another algorithm.
.scale_backend <- function() {
  mode <- getOption("exdqlm.scale_backend","auto")
  if (!is.character(mode) || length(mode)!=1L || !mode %in% c("auto","cpp","R"))
    stop("exdqlm.scale_backend must be 'auto', 'cpp' or 'R'")
  if (mode=="R") return("R")
  if (exists("_exdqlm_cpp_scale_logI",inherits=TRUE)) return("cpp")
  if (mode=="cpp") stop("Compiled scale kernels unavailable. Reinstall the package")
  "R"
}

.scale_logI_cpp <- function(k,x,y) {
  z <- cpp_scale_logI(k,x,y)
  failed <- !is.finite(z)
  if(any(failed)) z[failed] <- mapply(.scale_logI,k,x[failed],y[failed])
  z
}

.scale_drawV_cpp <- function(x,y) {
  z <- stats::rnorm(length(x))
  p <- stats::runif(length(x))
  cpp_scale_vdraw(x,y,z,p)
}

# Lower-truncated N(m,sd^2) at zero. In the far tail, invert neither
# Phi nor an almost cancelling m + sd*z. Instead sample the excess over
# the truncation point using an exponential rejection envelope.
.scale_drawH <- function(m,sd) {
  a <- -m/sd
  j <- a>8
  if(!any(j))
    return(m+sd*stats::qnorm(log(stats::runif(length(m)))+
        stats::pnorm(-a,log.p=TRUE),lower.tail=FALSE,log.p=TRUE))
  h <- numeric(length(m))
  h[!j] <- m[!j]+sd[!j]*stats::qnorm(log(stats::runif(sum(!j)))+
        stats::pnorm(-a[!j],log.p=TRUE),lower.tail=FALSE,log.p=TRUE)
  pending <- which(j)
  while(length(pending)) {
    t <- a[pending]
    rate <- t+2/(sqrt(t*t+4)+t)
    excess <- stats::rexp(length(t),rate)
    accept <- -stats::rexp(length(t)) <= -.5*(excess-1/rate)^2
    done <- pending[accept]
    h[done] <- sd[done]*excess[accept]
    pending <- pending[!accept]
  }
  h
}
