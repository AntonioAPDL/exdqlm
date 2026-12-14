test_that("weights can be shared across methods and split calibration stays paired", {
  set.seed(811)
  x <- seq(-1,1,length.out=20)
  y <- .3+x+rnorm(20)
  X <- cbind(1,x)
  fit <- exalStaticLDVB(y,X,.4,al.ind=TRUE,scale_model=exal_scale(),n.samp=5,verbose=FALSE)
  a <- exal_calibrate(fit,"global",split=TRUE,y=c(-1,0,4),X=X[1:3,])
  b <- exal_uncertainty(a,2,weights=matrix(1e308,2,20),
                        split_weights=rbind(c(8,1,1),c(1,1,8)),seed=24)
  expect_equal(b$weights,matrix(1,2,20))
  expect_equal(rowSums(b$split_weights),rep(3,2))
  expect_equal(b$draws[1,1],-1)
  expect_equal(b$draws[2,3],4)
  expect_equal(b$mean_mcse,apply(b$draws,2,sd)/sqrt(2))
  expect_error(exal_uncertainty(a,2,split_weights=matrix(-1,2,3)),"positive")
  expect_error(exal_uncertainty(fit,2,split_weights=matrix(1,2,3)),"split")
  expect_error(exal_uncertainty(fit,2,checkpoint=tempfile()),"requires a seed")
  err <- tryCatch(exal_uncertainty(fit,2,refit=function(w) stop("deliberate"),seed=23),
                  exalRefitError=identity)
  expect_s3_class(err,"exalRefitError")
  expect_equal(err$index,1L)
  expect_equal(sum(err$weights),20)
  expect_match(err$message,"deliberate")
})

test_that("MCMC restart preserves draws and rejects incompatible inputs", {
  set.seed(225)
  fit <- exalStaticMCMC(rnorm(8),matrix(1,8),.3, fixed_gamma=0, fixed_sigma=.4,
                        n.burn=3,n.mcmc=6,verbose=FALSE)
  saved <- serialize(fit,NULL)
  here <- tempfile()
  on.exit(unlink(here,recursive=TRUE),add=TRUE)
  old <- .Random.seed
  z <- exal_uncertainty(fit,3,seed=28,checkpoint=here)
  expect_identical(old,.Random.seed)
  expect_identical(z,exal_uncertainty(fit,3,seed=28))
  unlink(file.path(here,"rep-000000002.rds"))
  expect_identical(z,exal_uncertainty(fit,3,seed=28,checkpoint=here))
  expect_identical(z,exal_uncertainty(unserialize(saved),3,seed=28,checkpoint=here))
  expect_error(exal_uncertainty(fit,3,seed=29,checkpoint=here),"inputs differ")
  file.copy(file.path(here,"rep-000000002.rds"),file.path(here,"rep-000000001.rds"),overwrite=TRUE)
  expect_error(exal_uncertainty(fit,3,seed=28,checkpoint=here),"Invalid saved replicate")
})

test_that("Unix scheduling preserves weights and inner RNG", {
  skip_on_os("windows")
  skip_on_cran()
  set.seed(916)
  f <- exalStaticMCMC(rnorm(9),matrix(1,9),.4,fixed_gamma=.1,fixed_sigma=.4,
                      n.burn=2,n.mcmc=4,verbose=FALSE)
  old <- .Random.seed
  a <- exal_uncertainty(f,4,seed=28,workers=2)
  expect_identical(old,.Random.seed)
  expect_identical(a,exal_uncertainty(f,4,seed=28,workers=1))
})

test_that("calendar weights are shared across sparse origins and methods", {
  x <- data.frame(origin=c(3,5,8,9,13),training_end=c(3,5,8,9,13),horizon=1,
                  available_time=c(4,6,9,10,14),target_time=c(4,6,9,10,14),
                  raw_q=0,y=c(-1,0,.1,2,1),spread=1,level=.5,method_id="A")
  y <- x[c(1,4,5),]; y$method_id <- "B"
  a <- exal_calibrate(rbind(x,y),"global",as_of=14)
  u <- exal_uncertainty(a,9,seed=625,block_length=3)
  expect_equal(u$blocks,c(0,0,1,2,3,0,2,3))
  expect_equal(u$weights[,1],u$weights[,2])
  expect_equal(u$weights[,1],u$weights[,6])
  expect_equal(u$weights[,4],u$weights[,7])
  expect_true(all(u$block_ess[,2]<=3+1e-12))
  expect_equal(rowSums(u$weights),rep(8,9))
})

test_that("cached block order agrees with a fresh shift for varying spreads and ties", {
  x <- data.frame(origin=1:7,horizon=1,level=.3,raw_q=0,y=c(1,2,1,3,0,-1,2),
                  spread=c(.5,1,2,2,1,1,1.5),series="item",method_id="A")
  b <- x
  b$level <- .7
  x <- rbind(x,b)
  set.seed(341)
  w <- rep(rexp(7),2)
  for(m in c("global","standardized","risk","two_parameter")) {
    cached <- .scale_block_shifter(x,m)
    expect_equal(cached(w),.scale_shifts(x,w,m))
    expect_equal(cached(w^2),.scale_shifts(x,w^2,m))
  }
})

test_that("analytic point refits reproduce full weighted exAL fit and endpoints", {
  set.seed(7001)
  x <- seq(-1,1,length.out=24)
  y <- .5+x+(1+.25*x)*rnorm(length(x))
  sm <- exal_scale("affine",Z=cbind(x),bounds=c(-.7,.7),support=c(-1,1),nodes=16)
  fit <- function(w) exalStaticLDVB(y,cbind(1,x),.3,scale_model=sm,case_weights=w,
                                     n.samp=8,max_iter=400,verbose=FALSE)
  a <- exal_calibrate(fit(rep(1,24)),"standardized")
  w <- matrix(rexp(72),3,24)
  u <- exal_uncertainty(a,3,weights=w,level=.8,interval="basic",seed=15)
  point <- predict(a)$corrected
  exact <- t(vapply(seq_len(3),function(i) {
    b <- fit(u$weights[i,])
    predict(exal_calibrate(b,"standardized"))$corrected
  },numeric(24)))
  expect_equal(u$draws,exact,tolerance=1e-8)
  q <- apply(exact,2,quantile,c(.1,.9),type=7,names=FALSE)
  expect_equal(u$summary$lower,2*point-q[2,],tolerance=1e-8)
  expect_equal(u$summary$upper,2*point-q[1,],tolerance=1e-8)
})
