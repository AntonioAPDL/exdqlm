test_that("paired refits preserve the estimator, scale and RNG", {
  set.seed(11)
  x <- seq(-1,1,length.out=20); X <- cbind(1,x); y <- x+rnorm(20)
  r <- exp(x)
  f <- exalStaticLDVB(y,X,.3,al.ind=TRUE,scale_model=exal_scale("known",offset=r),
                      n.samp=8,verbose=FALSE)
  expect_true(f$converged)
  raw <- exal_quantile(f)
  expect_true(all(is.finite(exal_quantile(f,target="predictive"))))
  for(m in c("global","risk","standardized","two_parameter","raw")) {
    a <- exal_calibrate(f,m)
    z <- predict(a)
    expect_equal(z$raw,raw)
    expect_equal(z$raw+z$shift,z$corrected)
    if(m=="standardized") expect_equal(z$shift/r,rep(sort((y-raw)/r)[6],20))
  }
  expect_error(exal_calibrate(f,"global",y=y+1),"split")
  a <- exal_calibrate(f,"risk")
  old <- .Random.seed
  u <- exal_uncertainty(a,B=2,weights=matrix(2,2,20),seed=5)
  expect_identical(.Random.seed,old)
  expect_equal(u$draws[1,],predict(a)$corrected)
  expect_equal(u$draws[2,],u$draws[1,])
  b <- exal_calibrate(f,"global",split=TRUE,y=y[1:5],X=X[1:5,],scale_data=r[1:5])
  w <- exal_uncertainty(b,B=3,seed=41,interval="basic")
  expect_equal(rowSums(w$split_weights),rep(5,3))
  expect_equal(rowSums(w$weights),rep(20,3))
  expect_error(exal_uncertainty(b,B=2,weights=matrix(0,2,20)),"positive")
})

test_that("calendar records respect delay, common weights and projection", {
  issue <- function(prefix,i,h,p) {
    stopifnot(length(prefix)==i,is.na(prefix[i]))
    data.frame(raw_q=rep(mean(prefix,na.rm=TRUE)-p,length(h)),spread=h)
  }
  x <- exal_rolling(1:24,3:16,1:2,issue,.2,1)
  b <- x; b$level <- .8; b$raw_q <- b$raw_q-1
  z <- rbind(x,b)
  a <- exal_calibrate(z,"standardized",as_of=15)
  expect_equal(max(a$records$target_time),14)
  expect_error(exal_calibrate(rbind(z,z),"global",as_of=15),"duplicate")
  z$y[z$available_time>15] <- -1e4
  expect_equal(exal_calibrate(z,"standardized",as_of=15)$shift,a$shift)
  f <- subset(z,origin==16)
  u <- exal_uncertainty(a,B=9,newdata=f,block_length=3,seed=42,monotone=TRUE)
  expect_equal(u$weights[,1],u$weights[,2])
  expect_true(all(u$block_ess >= 1))
  score <- exal_score(a,f,18,monotone=TRUE)
  expect_true(all(score$available_time<=18))
  expect_true(all(score$corrected_loss>=0))
  expect_true(all(u$draws[,1:2]<=u$draws[,3:4]))
  expect_error(predict(a,x),"later")
  expect_error(exal_uncertainty(a,B=2,block_length=40),"blocks")
  out <- exal_trajectory(3,function(x) x+1,identity,identity,function(x,y) x,B=4)
  expect_equal(out$lower,2)
  expect_equal(out$upper,2)
})

test_that("fractional MCMC refits preserve fixed parameters", {
  set.seed(83)
  y <- c(-.7,.1,.8,1,2)
  a <- exalStaticMCMC(y,matrix(1,5),.3,fixed_sigma=.5,fixed_gamma=-.36,
                      n.burn=3,n.mcmc=7,verbose=FALSE)
  u <- exal_uncertainty(a,B=3,seed=19)
  expect_true(all(is.finite(u$draws)))
  expect_equal(u$draws,exal_uncertainty(a,B=3,seed=19)$draws)
})
