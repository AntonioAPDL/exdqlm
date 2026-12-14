test_that("reporting lags mask all unreleased outcomes, including at the issue time", {
  issue <- function(prefix,i,h,p) {
    stopifnot(length(prefix)==i,all(is.na(prefix[(i-1):i])))
    data.frame(horizon=h,raw_q=mean(prefix,na.rm=TRUE)+qnorm(p)*sqrt(h+2),
               spread=sqrt(h+2))
  }
  x <- 1:60
  y <- x
  y[15:60] <- rev(y[15:60])+200
  run <- function(series) exal_rolling(series,5:16,c(1,3,5,10,20),issue,.3,reporting_lag=2)
  a <- run(x)
  b <- run(y)
  expect_identical(a$raw_q,b$raw_q)
  expect_identical(a$available_time,a$target_time+2)
  train <- function(z) exal_calibrate(z,"global",as_of=16,lead_ends=c(1,5,20))
  expect_identical(train(a)$shift,train(b)$shift)
  expect_identical(max(train(a)$records$target_time),14)
})

test_that("a transfer input acts on its own date through the lagged coefficient", {
  z <- c(2,0,-1,0,0,3)
  dyn <- .prepare_transfer_inputs(y=seq_along(z),X=matrix(z),model=polytrendMod(1,0,1),
                                  df=1,dim.df=1,lam=.6,tf.df=1,tf.m0=c(.3,-.8),
                                  tf.C0=diag(2))$tf.model
  a <- dyn$m0
  zeta <- numeric(length(z))
  for(i in seq_along(z)) {
    a <- drop(dyn$GG[,,i]%*%a)
    zeta[i] <- sum(dyn$FF[,i]*a)
  }
  exact <- .6^seq_along(z)*.3-.8*as.numeric(stats::filter(z,.6,method="recursive"))
  expect_equal(zeta,exact,tolerance=1e-12)
})
