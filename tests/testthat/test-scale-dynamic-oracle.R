test_that("state moments and FFBS match dense conditioning with singular innovations", {
  prior <- options(exdqlm.scale_backend="R")
  on.exit(options(prior),add=TRUE)
  p <- 2L
  n <- 7L
  f <- rbind(rep(1,n),seq(-.7,.4,length.out=n))
  g <- array(0,c(p,p,n))
  q <- g
  initial <- list(m0=c(.2,-.5),C0=matrix(c(1,.2,.2,.4),2))
  for(i in seq_len(n)) {
    g[,,i] <- matrix(c(.8,.05,.12*i,.9),2)
    q[,,i] <- tcrossprod(c(.08*i,-.1))
  }
  obs <- c(TRUE,FALSE,TRUE,FALSE,FALSE,TRUE,TRUE)
  dyn <- list(F=f,G=g,Q=q,model=initial,obs=obs)
  y <- c(-.5,.7,.4,.25)
  v <- c(.08,.4,.1,.3)
  # Construct the joint prior through stacked linear structural equations.
  # Transform the PSD innovation covariance, never invert it.
  ix <- function(t) t*p+seq_len(p)
  L <- diag(p*(n+1))
  W <- 0*L
  W[ix(0),ix(0)] <- initial$C0
  H <- matrix(0,n,nrow(L))
  for(i in seq_len(n)) {
    L[ix(i),ix(i-1)] <- -g[,,i]
    W[ix(i),ix(i)] <- q[,,i]
    H[i,ix(i)] <- f[,i]
  }
  A <- solve(L)[-ix(0),]
  C <- A%*%W%*%t(A)
  m <- A%*%c(initial$m0,rep(0,p*n))
  H <- H[obs,-ix(0)]
  D <- H%*%C%*%t(H)+diag(v)
  K <- C%*%t(H)%*%solve(D)
  exact <- drop(m+K%*%(y-H%*%m))
  posterior <- C-K%*%H%*%C
  set.seed(325)
  r <- .scale_state(dyn,y,v,TRUE)
  options(exdqlm.scale_backend="cpp")
  set.seed(325)
  a <- .scale_state(dyn,y,v,TRUE)
  for(key in c("fm","fC","sm","sC","J","lag","logZ","neg_kl","variance","standard.forecast.errors"))
    expect_equal(a[[key]],r[[key]],tolerance=2e-10)
  expect_equal(a$path,r$path,tolerance=1e-7)
  expect_equal(as.numeric(a$sm),exact,tolerance=2e-11)
  for(i in seq_len(n)) {
    j <- ix(i-1)
    expect_equal(a$sC[,,i],posterior[j,j],tolerance=2e-11)
    if(i<n) expect_equal(a$lag[,,i],posterior[j,j+p],tolerance=2e-11)
  }
  expect_lte(a$neg_kl,0)
  expect_identical(a$neg_kl,.scale_state(dyn,y,v,FALSE)$neg_kl)
  expect_error(.scale_state(dyn,y,-v,TRUE),"noise")
  expect_error(cpp_scale_path(a$sm,a$J,a$root,matrix(0,1)),"FFBS inputs")
})

test_that("conditioning preserves variance at high precision and deterministic transitions", {
  prior <- options(exdqlm.scale_backend="cpp")
  on.exit(options(prior),add=TRUE)
  a <- list(model=list(m0=0,C0=matrix(1)),F=matrix(1,1,3),
            G=array(1,c(1,1,3)),Q=array(0,c(1,1,3)),obs=c(TRUE,FALSE,TRUE))
  for(method in c("R","cpp")){
    options(exdqlm.scale_backend=method)
    b <- .scale_state(a,c(1,1),c(1e-20,1e-20),TRUE)
    expect_equal(c(b$sC)*1e20,rep(.5,3),tolerance=1e-10)
    expect_equal(diff(c(b$path)),c(0,0),tolerance=1e-13)
  }
})

test_that("dynamic predictions align terminal samples and invert the conditional CDF mixture", {
  set.seed(818)
  n <- 14L
  y <- rnorm(n)
  m <- polytrendMod(1,0,1)
  r <- exp(seq(-1,1,length.out=n))
  sm <- exal_scale("known",offset=r)
  z <- exdqlmLDVB(y,.3,m,1,n.samp=20,scale_model=sm,evolution=matrix(0),
                  vb_control=list(max_iter=15),verbose=FALSE)
  old <- .Random.seed
  a <- stats::predict(z,n,2,matrix(1),matrix(1),return.draws=TRUE,
                      n.samp=24,future_scale=c(.7,1.2),future_evolution=matrix(0),
                      predictive_method="mixture",seed=12)
  expect_identical(.Random.seed,old)
  expect_equal(a$signal_draws[2,],z$samp.theta[1,n,a$draw_index])
  for(i in 1:2) {
    prob <- vapply(a$draw_index,function(j) pexal(a$predictive_quantile[i],z$p0,
      z$samp.theta[1,n,j],as.numeric(z$samp.sigma[j])*c(.7,1.2)[i],
      as.numeric(z$samp.gamma[j])),numeric(1))
    expect_equal(mean(prob),z$p0,tolerance=5e-8)
  }
  expect_error(exdqlmForecast(0,1,z),"integer")
  expect_error(exdqlmForecast(n,1,z,matrix(1),matrix(NA)),"finite numeric")
  expect_error(exdqlmForecast(n,1,z,matrix(1),matrix(1),future_scale=1,
                               future_evolution=matrix(-1e-12)),"positive semidefinite")
  z$samp.sigma <- z$samp.sigma[-1]
  expect_error(exdqlmForecast(n,1,z,matrix(1),matrix(1),return.draws=TRUE,
                                future_scale=1,future_evolution=matrix(0)),"aligned")
})

test_that("dynamic MCMC accepts matching variational starts and honors thinning", {
  set.seed(635)
  n <- 12L
  y <- rnorm(n)
  M <- polytrendMod(1,0,1)
  sm <- exal_scale("log",Z=matrix(seq(-.5,.5,length.out=n)))
  v <- exdqlmLDVB(y,.4,M,1,scale_model=sm,evolution=matrix(.01),dqlm.ind=TRUE,
                  verbose=FALSE,n.samp=5,vb_control=list(max_iter=400))
  expect_true(v$converged)
  b <- exdqlmMCMC(y,.4,M,1,scale_model=sm,evolution=matrix(.01),dqlm.ind=TRUE,
                  verbose=FALSE,n.burn=2,n.mcmc=4,mcmc_control=list(thin=2),vb_init_fit=v)
  expect_equal(b$thin,2)
  expect_equal(b$n.mcmc,4)
  expect_identical(b$warm_start$source,"vb_init_fit")
  expect_error(exdqlmMCMC(y+1,.4,M,1,scale_model=sm,evolution=matrix(.01),
    dqlm.ind=TRUE,verbose=FALSE,n.burn=2,n.mcmc=4,vb_init_fit=v),"matching prefix")
  expect_error(exdqlmLDVB(c(y[1],rep(NA_real_,n-1L)),.3,M,1,scale_model=sm),
               "rank on observed rows")
})
