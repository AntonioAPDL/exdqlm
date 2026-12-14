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
  if(g==0) return(log(tau*(1-tau)/t)-e/t*(tau-(e<0)))
  a <- .scale_abc(g,tau); z <- e/t*sign(g); h <- abs(a$H)
  p <- if(g<0) 1-a$p else a$p
  b <- p*h; d <- (1-p)*h
  l <- (1-p)*z+d*d/2+stats::pnorm(-pmax(z/h,0)-d,log.p=TRUE)
  j <- z>0
  if(any(j)) {
    u <- stats::pnorm(z[j]/h-b,log.p=TRUE)
    v <- -p*z[j]+b*b/2+u+log(-expm1(stats::pnorm(-b,log.p=TRUE)-u))
    l[j] <- pmax(l[j],v)+log1p(exp(-abs(l[j]-v)))
  }
  log(2*p*(1-p)/t)+l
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
  r <- (sqrt(z)+sqrt(z+4*sqrt(x*y)))^2/(4*y)
  ifelse(stats::runif(length(x))<=1/(1+sqrt(x/y)/r),r,x/y/r)
}
.scale_ratio <- function(d,Z,link,offset) switch(link,fixed=offset,log=exp(drop(Z%*%d)),affine=1+drop(Z%*%d))
.scale_sl <- function(x,f,w,lower=-Inf,upper=Inf){
  if(x<lower || x>upper) stop("Slice start outside support")
  h <- f(x)-stats::rexp(1); stopifnot(is.finite(h))
  a <- x-stats::runif(1)*w; b <- a+w
  while(a>lower && f(a)>h) a <- a-w
  while(b<upper && f(b)>h) b <- b+w
  a <- max(a,lower); b <- min(b,upper)
  repeat {
    u <- stats::runif(1,a,b)
    if(f(u)>=h) return(u)
    if(u<x) a <- u else b <- u
  }
}
