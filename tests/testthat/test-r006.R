test_that("GIG order derivatives agree with independent log-scale integration", {
  for (n in c(8, 500, 1300)) {
    k <- -2.1 - 1.5*n
    x <- 2*n
    y <- n * seq(.02, 2, length.out = 20)^2
    ref <- vapply(y, function(a) {
      mode <- log(x / (sqrt(k^2 + x*a) - k))
      f <- function(u) k*u - (x*exp(-u) + a*exp(u))/2
      I <- function(j) integrate(function(d) d^j * exp(f(mode+d) - f(mode)),
        -Inf, Inf, rel.tol = 1e-11, abs.tol = 1e-14)$value
      c(mode + I(1)/I(0), I(2)/I(0) - (I(1)/I(0))^2)
    }, numeric(2))
    grid <- .exal_grid_logmom(rep(k, 20), rep(x, 20), y)
    expect_lt(max(abs(ref[1, ] - grid$mean)), 1e-7)
    expect_lt(max(abs(ref[2, ] - grid$variance)), 1e-7)
    expect_lt(max(abs(ref[2, ] - vapply(y, function(a)
      .exal_gig_varlog(k, x, a), numeric(1)))), 1e-7)
  }
  expect_equal(.exal_gig_varlog(-3, 1, 0), trigamma(3))
})

test_that("joint kernel includes the shape-dependent Gaussian determinant", {
  e <- c(-.4, .1, .6)
  v <- c(.3, 1, 1.2)
  h <- c(.5, .7, .1)
  ss <- .exal_sigmagam_stats_from_vectors(e, 1/v, v, h, a_sigma=3, b_sigma=2)
  errors <- sapply(c(-.1, 0, .25), function(g) {
    p <- p.fn(.4, g)
    A <- (1-2*p)/(p*(1-p))
    B <- 2/(p*(1-p))
    H <- abs(g)/(as.numeric(g > 0) - p)
    sapply(c(.2, 1, 2), function(s) {
      ref <- sum(dnorm(e, A*v + s*H*h, sqrt(s*B*v), log=TRUE) +
                 dexp(v, 1/s, log=TRUE)) - 4*log(s) - 2/s
      .exal_joint_log_kernel(s, g, ss, .4, 0) - ref
    })
  })
  expect_lt(diff(range(errors)), 1e-11)
})

test_that("fixed legacy coordinates survive estimation and sampling", {
  set.seed(606)
  y <- rnorm(16)
  M <- polytrendMod(1, 0, 1)
  for (j in 1:3) {
    a <- exdqlmLDVB(y, .3, M, .96, 1, fix.gamma=j!=2, gam.init=.3,
      fix.sigma=j!=1, sig.init=1.7, n.samp=12, verbose=FALSE,
      vb_control=list(max_iter=4, sigmagam=list(freeze_warmup_iters=0L)))
    if (j != 2) {
      expect_true(all(a$samp.gamma == .3))
      expect_equal(a$gammasig.out$V.gam, 0)
    }
    if (j != 1) {
      expect_true(all(a$samp.sigma == 1.7))
      expect_equal(a$gammasig.out$V.sigma, 0)
    }
  }
  for (al in c(FALSE, TRUE)) {
    z <- exdqlmMCMC(y, .3, M, .96, 1, dqlm.ind=al, fix.sigma=TRUE,
      sig.init=1.7, n.burn=2, n.mcmc=5, verbose=FALSE,
      PriorSigma=list(a_sig=.8, b_sig=2), init.from.vb=FALSE)
    expect_true(all(z$samp.sigma == 1.7))
  }
})

test_that("GIG draws preserve very small scales and reciprocal orders", {
  set.seed(608)
  a <- .sample_gig_devroye_required(4000, -4, 1e-16, 2e-16)
  expect_lt(abs(mean(a)*1e16 - 1/3), .025)
  b <- .sample_gig_devroye_required(4000, .5, 2, 0)
  expect_lt(abs(mean(b) - .5), .04)
  expect_error(.sample_gig_devroye_required(1, .5, 1, -1))
  expect_error(.sample_gig_devroye_pairs_required(1, .5, NA, 1))
})

test_that("independence proposals match the covariance in their MH density", {
  V <- matrix(c(3, .8, .8, .7), 2)
  R <- chol(V)
  L <- vapply(1:2, function(i) .exal_proposal_step(R, diag(2)[, i]), numeric(2))
  expect_equal(tcrossprod(L), V, tolerance = 1e-13)
  expect_equal(forwardsolve(t(R), L), diag(2), tolerance = 1e-13)
  set.seed(618)
  x <- seq(-1, 1, length.out = 10)
  f <- exalStaticMCMC(x + rnorm(10), cbind(1, x), .4, n.burn=3, n.mcmc=5,
    p.global.eta.jump=1, mh.proposal="rw", verbose=FALSE,
    sigmagam_controls=list(freeze_burnin_iters=0L))
  expect_true(all(is.finite(f$samp.gamma)))
  expect_true(sum(f$mh.diagnostics$trace$gamma_global_jump_attempts) > 0)
})
