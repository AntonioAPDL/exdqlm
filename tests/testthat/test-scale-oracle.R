test_that("both shape branches equal direct half-normal convolutions", {
  # Pick the AL rate first. This avoids inverting the parameterization in
  # the same way as the production likelihood.
  for (g in c(-.8, -1e-6, 0, .001, .75)) {
    p <- .42
    H <- if (g < 0) g/p else g/(1-p)
    mass <- 2 * stats::pnorm(-abs(g)) * exp(.5*g^2)
    tau <- if (g < 0) 1-(1-p)*mass else p*mass
    sigma <- .63
    z <- c(-2, -.1, 0, .1, 2)
    ref <- vapply(z, function(x) {
      f <- function(h) {
        e <- x/sigma-H*h
        2*stats::dnorm(h)*p*(1-p)*exp(-e*(p-(e<0)))/sigma
      }
      k <- if (H != 0) max(0,min(12,x/sigma/H)) else 0
      stats::integrate(f,0,k,rel.tol=1e-10)$value +
        stats::integrate(f,k,Inf,rel.tol=1e-10)$value
    }, numeric(1))
    expect_equal(exp(.scale_logf(z,sigma,g,tau)),ref,tolerance=2e-8)
    expect_equal(as.numeric(pexal(0,tau,0,sigma,g)),tau,tolerance=1e-6)
  }
})

test_that("collapsed and fixed sigma kernels agree with direct joint probabilities", {
  tau <- .35
  e <- c(-.9, .25, 1.1)
  v <- c(.4, .2, 1.2)
  h <- c(1, .3, .8)
  r <- c(.4, 1, 1.6)
  ig <- c(3,1)
  g <- c(-.3, 0, .6)
  S <- .scale_six(e,e^2,1/v,v,h,h^2,1/r,r,rep(1,3))
  direct <- function(gamma,sigma) {
    p <- if (gamma < 0) 1-(1-tau)/(2*stats::pnorm(gamma)*exp(gamma^2/2)) else
      tau/(2*stats::pnorm(-gamma)*exp(gamma^2/2))
    A <- 1/p-1/(1-p)
    B <- 2/p+2/(1-p)
    H <- if (gamma < 0) gamma/p else gamma/(1-p)
    t <- sigma*r
    sum(stats::dnorm(e,A*v+H*t*h,sqrt(B*t*v),log=TRUE)+
        stats::dexp(v,1/t,log=TRUE))+
      stats::dgamma(1/sigma,ig[1],rate=ig[2],log=TRUE)-2*log(sigma)
  }
  fixed <- vapply(g,direct,numeric(1),sigma=.6)
  collapsed <- vapply(g,function(a) {
    log(stats::integrate(function(s) vapply(s,function(z) exp(direct(a,z)),numeric(1)),
                         0, Inf, rel.tol=1e-9,abs.tol=1e-16)$value)
  },numeric(1))
  q <- .scale_terms(g,tau,S,length(e),ig,0)
  expect_equal(diff(q$l-.5*(q$x/.6+.6*q$y)),diff(fixed),tolerance=1e-7)
  expect_equal(diff(q$l+mapply(.scale_logI,q$k,q$x,q$y)),diff(collapsed),tolerance=1e-7)
})

test_that("latent GIG and scale draws have independently integrated moments", {
  set.seed(495)
  law <- function(k,x,y) {
    mass <- function(power) stats::integrate(function(z) z^(k+power-1)*exp(-.5*(x/z+y*z)),
                                             0,Inf,rel.tol=1e-10)$value
    first <- mass(1)/mass(0)
    c(mean=first,sd=sqrt(mass(2)/mass(0)-first^2))
  }
  h <- law(.5,1.7,1.2)
  v <- .scale_drawV(rep(1.7,8000),rep(1.2,8000))
  expect_lt(abs(mean(v)-h[1]),6*h[2]/sqrt(length(v)))
  h <- law(-5,4,.8)
  s <- replicate(2500,.scale_drawS(-5,4,.8))
  expect_lt(abs(mean(s)-h[1]),6*h[2]/sqrt(length(s)))
})

test_that("log link Gaussian block is stationary in mean and full covariance", {
  x <- seq(-1,1,length.out=13)
  Z <- cbind(x,x^2)
  Q <- matrix(c(2,.2,.2,3),2)
  d <- 1+.4*x
  f <- .5+x^2
  w <- 1+.6*x
  sm <- exal_scale("log", Z=Z, mean=c(.1,-.1), precision=Q)
  ans <- .scale_logblock(c(0,0),diag(2)*.1,Z,d,f,w,sm)
  fun <- function(b) {
    m <- b[1:2]
    V <- matrix(b[c(3,4,4,5)],2)
    a <- drop(Z%*%m)
    z <- diag(Z%*%V%*%t(Z))/2
    -.5*sum(Q*V)-.5*sum((m-sm$mean)*(Q%*%(m-sm$mean)))+.5*log(det(V))-
      sum(w*(1.5*a+d*exp(z-a)+f*exp(z+a)))
  }
  par <- c(ans$m,ans$C[c(1,2,4)])
  score <- apply(diag(5)*1e-6,2,function(u) (fun(par+u)-fun(par-u))/2e-6)
  expect_lt(max(abs(score)),2e-5)
})

test_that("profiled local AL bound agrees with a scalar smoothed check loss", {
  # At the conditional variational optimum for v and fixed sigma, integrating
  # exp(E_qbeta[log p(y,v|beta)]) replaces |e| by sqrt(E[e^2]).
  x <- seq(-1,1,length.out=11)
  X <- cbind(1,x)
  y <- .2+x+cos(4*x)
  r <- 1+.4*x
  w <- 1-.5*x
  tau <- .27
  s <- .67
  f <- exalStaticLDVB(y,X,tau,V0=diag(2),al.ind=TRUE,case_weights=w,
                      scale_model=exal_scale("known",offset=r),fixed_sigma=s,
                      n.samp=2,tol=1e-8,verbose=FALSE)
  b <- f$qbeta$m
  V <- f$qbeta$V
  e <- y-drop(X%*%b)
  smooth_loss <- (tau-.5)*e+.5*sqrt(e^2+diag(X%*%V%*%t(X)))
  neg_kl <- .5*(2+log(det(V))-sum(diag(V))-sum(b^2))
  bound <- neg_kl+sum(w*(log(tau*(1-tau)/(s*r))-smooth_loss/(s*r)))
  expect_true(f$converged)
  expect_equal(utils::tail(f$misc$elbo,1),bound,tolerance=1e-9)
})

test_that("integrating the normal-exponential latent reproduces the AL density", {
  for (tau in c(.025,.5,.95)) {
    s <- .73
    a <- 1/tau-1/(1-tau)
    b <- 2*(1/tau+1/(1-tau))
    for (y in c(-.4,0,.9)) {
      value <- stats::integrate(function(u) {
        # v = u^2 removes the integrable singularity at zero residual.
        2*u*stats::dnorm(y,a*u^2,sqrt(b*s)*u)*stats::dexp(u^2,1/s)
      },0,Inf,rel.tol=1e-9)$value
      target <- tau*(1-tau)/s*exp(-y*(tau-(y<0))/s)
      expect_equal(value,target,tolerance=1e-8)
    }
  }
})
