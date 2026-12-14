test_that("large GIG orders and small positive psi retain their likelihood", {
  expect_equal(.exal_gig_log_integral(-751, 400, .01), 240.2463, tolerance = 1e-6)
  expect_equal(.exal_gig_log_integral(-4, 1e14, 1e-13), -125.1078, tolerance = 1e-6)
  expect_true(is.finite(.exal_gig_moment(-751, 400, .01, 1)))
})
test_that("a fixed normalized slab has zero log variance", {
  pr <- .static_beta_prior_make("rhs", 3, numeric(3), diag(3), list(zeta2_fixed=1))
  a <- pr$update_vb(pr$init_vb(),list(m=c(0,.8,.1),V=diag(3)))
  expect_equal(a$Sigma_full[5,], rep(0,5))
  expect_true(is.finite(pr$elbo_vb(a,list(m=c(0,.8,.1),V=diag(3)))))
})
test_that("scale design checks rank, support and future columns", {
  expect_error(exal_scale("log",Z=cbind(1,1:4)), "intercept")
  expect_error(exal_scale("known",offset=c(0,1)), "positive")
  expect_error(exal_scale("affine",Z=cbind(1:4),support=c(1,4),bounds=c(-.3,.1)), "positivity")
  x <- seq(-1,1,length.out=10)
  sm <- exal_scale("log",Z=cbind(x))
  expect_error(.scale_new(sm,cbind(y=x),10),"columns")
  expect_error(.scale_new(sm,cbind(x=x+5),10),"range")
})

test_that("weighted CAVI agrees with explicit case replication", {
  set.seed(612)
  x <- seq(-1,1,length.out=14)
  y <- x+rnorm(14)
  w <- rep(1:2,7)
  f <- function(j,z) exalStaticLDVB(y[j],cbind(1,x[j]),.3,case_weights=z,
        scale_model=exal_scale("log",Z=cbind(x[j]),nodes=16),n.samp=3,verbose=FALSE)
  a <- f(1:14,w)
  b <- f(rep(1:14,w),NULL)
  expect_equal(a$qbeta,b$qbeta,tolerance=1e-7)
  expect_equal(a$misc$elbo,b$misc$elbo,tolerance=1e-7)
  expect_length(unique(a$qv$psi),14)
})

test_that("both likelihoods and three priors retain aligned draws", {
  set.seed(341)
  x <- seq(-1,1,length.out=12)
  y <- x+rnorm(12)
  for(al in c(TRUE,FALSE)) for(pr in c("rhs","rhs_ns","ridge")) {
    sm <- exal_scale("affine",Z=cbind(x),bounds=c(-.6,.6),support=c(-1,1),nodes=12)
    a <- exalStaticMCMC(y,cbind(1,x),.3,scale_model=sm,n.mcmc=6,n.burn=2,thin=2,
                        beta_prior=pr,al.ind=al,verbose=FALSE)
    expect_equal(dim(a$observation_scale$draws),c(6L,1L))
    expect_true(all(is.finite(a$samp.beta)))
    if(al) expect_true(all(a$samp.gamma==0))
    b <- exalStaticLDVB(y,cbind(1,x),.3,scale_model=sm,n.samp=5,max_iter=5,
                        beta_prior=pr,dqlm.ind=al,verbose=FALSE)
    expect_true(all(is.finite(b$misc$elbo)))
    expect_true(all(abs(b$observation_scale$draws)<.6))
  }
})
