test_that("surviving slopes cannot hide opposing normalized RHS scale bounds", {
  ctrl <- .static_parse_beta_prior_controls(list(tau0=.25))
  s <- .static_rhs_init_vb_state(5L,ctrl)
  s$eta_tau_hat <- -39.89
  s$eta_lambda_hat <- c(0,40-1e-10,40,0,0)
  q <- list(m=c(1,1.76,-1.59,0,0),V=diag(5))
  s$collapse_diag <- .static_rhs_collapse_diag(s,q,ctrl)
  expect_true(s$collapse_diag$collapse_flag)
  expect_false(s$collapse_diag$slope_collapse)
  expect_true(s$collapse_diag$scale_boundary)
  expect_equal(s$collapse_diag$local_at_upper,2:3)
  pr <- .static_beta_prior_make("rhs",5L,numeric(5),diag(5),list(tau0=.25))
  z <- pr$summary_vb(s)
  expect_equal(z$tau_lambda,exp(s$eta_lambda_hat[-1]+s$eta_tau_hat))
  expect_warning(.static_rhs_maybe_warn_collapse(z,ctrl),"upper bound")
  # An unshrunk intercept at a bound, or a small tau by itself, cannot trigger this diagnostic.
  s$eta_lambda_hat <- c(40,30,30,0,0)
  expect_false(.static_rhs_collapse_diag(s,q,ctrl)$scale_boundary)
  s$eta_lambda_hat[2] <- 40
  ctrl$rhs_vb <- "gaussian"
  expect_false(.static_rhs_collapse_diag(s,q,ctrl)$scale_boundary)
  ctrl$rhs_vb <- "laplace_delta"
  s$eta_tau_hat <- 0
  expect_false(.static_rhs_collapse_diag(s,q,ctrl)$scale_boundary)
})

test_that("a lower-bound tau with a surviving slope is also diagnosed", {
  ctrl <- .static_parse_beta_prior_controls(list(tau0=.25))
  s <- .static_rhs_init_vb_state(4L,ctrl)
  s$eta_tau_hat <- -39.99993
  s$eta_lambda_hat <- c(0,38.75,0,0)
  q <- list(m=c(1,.4,0,0),V=diag(4))
  d <- .static_rhs_collapse_diag(s,q,ctrl)
  expect_true(d$scale_boundary)
  expect_true(d$collapse_flag)
  expect_length(d$local_at_upper,0)
  expect_match(d$warning,"lower search bound")
})

test_that("a released global scale contributes to the stopping statistic immediately", {
  set.seed(94523)
  X <- cbind(1,matrix(rnorm(30*35),30)%*%chol(.8^abs(outer(2:36,2:36,"-"))))
  invisible(rnorm(35000)) # independent held-out design in the validation fixture
  y <- 1+2*X[,2]-1.5*X[,3]+rnorm(30)
  f <- exalStaticLDVB(y,X,.5,al.ind=TRUE,beta_prior="rhs",
    beta_prior_controls=list(tau0=.25,init_tau=.05,rhs_vb="gaussian"),
    scale_model=exal_scale(nodes=32),n.samp=4,max_iter=51,verbose=FALSE)
  expected <- abs(f$beta_prior$summary$log_tau-log(.05))/(1+abs(log(.05)))
  expect_gt(expected,1e-4)
  expect_true(f$diagnostics$change >= expected-1e-10)
  expect_false(f$converged)
})
