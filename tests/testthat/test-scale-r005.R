test_that("product-coordinate updates optimize global location without changing the target", {
  for (fixed in list(NULL,1.3)) {
    ctrl <- .static_parse_beta_prior_controls(list(rhs_vb="product_gaussian",
      tau0=.25,init_tau=.7,zeta2_fixed=fixed,freeze_tau_iters=0))
    s <- .static_rhs_init_vb_state(4L,ctrl)
    beta2 <- c(.3,2,.01,.4)
    sched <- list(tau_warmup=FALSE,update_tau_only=FALSE)
    run <- function(ctrl) .static_rhs_gaussian_params(
      .static_rhs_gaussian_update(s,beta2,ctrl,sched),ctrl)
    a <- run(ctrl)
    ctrl$rhs_vb <- "gaussian"
    b <- run(ctrl)
    expect_equal(a$S,b$S)
    expect_equal(a$m[1:3]+a$m[4],b$m[1:3]+b$m[4])
    ev <- function(z) .static_rhs_gaussian_eval(z$m,z$S,beta2[-1],ctrl)
    expect_gte(ev(a)$value,ev(b)$value-1e-10)
    expect_lt(abs(ev(a)$dm[4]-sum(ev(a)$dm[1:3])),1e-6)
  }
})

test_that("unresolved quadrature blocks weighted inference even at a fixed point", {
  set.seed(8912)
  x <- seq(-1,1,length.out=24)
  fit <- exalStaticLDVB(x+rnorm(24),cbind(1,x),.4,al.ind=TRUE,
    scale_model=exal_scale(),n.samp=2,verbose=FALSE)
  bad <- fit
  bad$diagnostics$grid_warning <- TRUE
  expect_error(exal_uncertainty(bad,B=2),"unresolved quadrature")
  cb <- function(w) { bad$case_weights <- w; bad }
  e <- tryCatch(exal_uncertainty(fit,B=2,refit=cb),exalRefitError=identity)
  expect_s3_class(e,"exalRefitError")
  expect_match(e$message,"unresolved quadrature")
  bad$diagnostics$grid_warning <- FALSE
  bad$beta_prior$summary$scale_boundary <- TRUE
  expect_error(exal_uncertainty(bad,B=2),"unresolved shrinkage")
})
