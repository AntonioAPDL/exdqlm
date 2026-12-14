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
