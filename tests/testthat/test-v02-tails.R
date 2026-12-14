test_that("exAL concentration near a large bound keeps the true left rate", {
  # Reference values use 65-digit log[2 exp(g^2/2) Phi(-g)] at the
  # binary64 input gamma, then the analytic negative-half density.
  x <- c(0,-1e8)
  ref <- c(-22.727827032345275,-36.199766854258145)
  expect_lt(max(abs(dexal(x,.001,gamma=797.8832,log=TRUE)-ref)),2e-7)
  for (tau in c(.001,.999)) {
    g <- if (tau<.5) 797.8832 else -797.8832
    for (side in c(TRUE,FALSE)) {
      lp <- c(-1,-50,-1000)
      q <- qexal(lp,tau,sigma=1e-8,gamma=g,lower.tail=side,log.p=TRUE)
      actual <- pexal(q,tau,sigma=1e-8,gamma=g,lower.tail=side,log.p=TRUE)
      expect_lt(max(abs(actual-lp)/(1+abs(lp))),1e-9)
    }
  }
  expect_error(rexal(1,sigma=Inf),"sigma")
})

test_that("truncated Gaussian moments, entropy and draws retain tail spread", {
  set.seed(4871)
  a <- c(8.5,100,1e6)
  mom <- .exdqlm_pos_truncnorm_moments(-a,1)
  h <- .exdqlm_pos_truncnorm_entropy(-a,1,total=FALSE)
  for (i in seq_along(a)) {
    # u = a*t, with t the positive excess. Integrate at scale O(1).
    raw <- function(j) integrate(function(u)
      u^j*exp(-u-.5*(u/a[i])^2),0,Inf,rel.tol=1e-11)$value
    mass <- raw(0)
    m <- raw(1)/mass
    m2 <- raw(2)/mass
    expect_equal(a[i]*mom$mean[i],m,tolerance=1e-10)
    expect_equal(a[i]^2*mom$second[i],m2,tolerance=1e-10)
    expect_equal(h[i],log(mass/a[i])+m+.5*m2/a[i]^2,tolerance=1e-10)
  }
  u <- sample_truncnorm(4000L,length(a),-a,rep(1,length(a)))
  expect_true(all(u>0))
  expect_lt(max(abs((colMeans(u)-mom$mean)*sqrt(nrow(u))/mom$sd)),6)
})

test_that("Gaussian draws respect singular support and reject indefinite inputs", {
  set.seed(103)
  z <- .exdqlm_ldvb_sample_gaussian(c(1,2),diag(c(1,0)),32)
  expect_identical(z[,2],rep(2,32))
  expect_error(.exdqlm_ldvb_sample_gaussian(c(1,2),diag(c(1,-.1)),32),
               "positive semidefinite")
  expect_error(.exdqlm_ldvb_sample_gaussian(0,matrix(-1),1),"positive semidefinite")
})
