test_that("large GIG log moments agree with inverse gamma and recurrence", {
  for (a in c(500,1500,15000,150000)) {
    expect_equal(.exal_gig_elog(-a,2*a,1e-9),log(a)-digamma(a),tolerance=2e-10)
    expect_lt(abs(.exal_gig_varlog(-a,2*a,1e-9)/trigamma(a)-1),1e-8)
    expect_equal(.exal_gig_varlog(-a,2*a,1),.exal_gig_varlog(a,1,2*a))
    expect_gt(.exal_gig_varlog(-a,2*a,1),0)
  }
})
test_that("readout precision repair is bounded and visible", {
  expect_identical(.readout_chol(diag(2))$U,chol(diag(2)))
  f <- .readout_chol(matrix(1e16,2,2))
  expect_true(f$repair['relative']<=1e-10)
  expect_error(.readout_chol(matrix(c(1,2,2,1),2)),"indefinite")
  expect_error(.readout_chol(matrix(Inf,1)),"Invalid")
})
