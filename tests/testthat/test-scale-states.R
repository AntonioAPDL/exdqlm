test_that("fixed evolution smoother matches dense conditioning with missing data", {
  y <- c(.3,.4,NA,.8)
  dyn <- list(model=list(m0=0,C0=matrix(1)),F=matrix(c(1,2,1,-1),1),
              G=array(c(.7,1.1,.6,.9),c(1,1,4)),Q=array(.25,c(1,1,4)),obs=!is.na(y))
  a <- .scale_state(dyn,y[dyn$obs],rep(1,3),FALSE)
  L <- diag(5); L[cbind(2:5,1:4)] <- -dyn$G[]
  C <- solve(crossprod(L,diag(c(1,rep(4,4)))%*%L)+diag(c(0,1,4,0,1)))
  expect_equal(drop(a$sm),drop(C%*%c(0,.3,.8,0,-.8))[-1])
  expect_equal(c(a$lag)[1:3],C[cbind(2:4,3:5)])
})

test_that("state paths, mask and forecast scales align", {
  set.seed(842)
  y <- rnorm(10); y[4] <- NA
  sm <- exal_scale("known", offset=seq(.5,1.5,length.out=10),nodes=12)
  M <- polytrendMod(1,0,1)
  for(al in c(TRUE,FALSE)) {
    a <- exdqlmLDVB(y,.3,M,1,n.samp=8,scale_model=sm,evolution=matrix(.1),
                    vb_control=list(max_iter=8),dqlm.ind=al,verbose=FALSE)
    b <- exdqlmMCMC(y,.3,M,1,n.burn=2,n.mcmc=8,scale_model=sm,evolution=matrix(.1),
                    init.from.vb=FALSE,dqlm.ind=al,verbose=FALSE)
    for(fit in list(a,b)) {
      expect_equal(dim(fit$samp.theta),c(1L,10L,8L))
      expect_error(stats::predict(fit,10,2,matrix(1),matrix(1)),"future_scale")
      pred <- stats::predict(fit,10,2,matrix(1),matrix(1),future_scale=c(1,2),
                    future_evolution=matrix(.1),return.draws=TRUE,joint_path=TRUE)
      expect_true(all(is.finite(pred$samp.fore)))
      expect_equal(dim(pred$signal_draws),c(2L,8L))
      expect_equal(pred$fQ[2]-pred$fQ[1],.1)
    }
  }
})

test_that("forecast inflation and transferred scale are explicit", {
  set.seed(102)
  N <- 10; y <- rnorm(N)
  sm <- exal_scale("log",Z=matrix(seq(-1,1,length.out=N)),nodes=10)
  M <- polytrendMod(1,0,1)
  a <- exdqlmLDVB(y,.3,M,.8,n.samp=4,scale_model=sm,dqlm.ind=TRUE,
                  vb_control=list(max_iter=4),verbose=FALSE)
  a$theta.out$fC[,,N] <- 1
  pred <- function(mode) exdqlmForecast(N,1,a,matrix(1),matrix(2),
    future_scale=matrix(.3),discount_forecast=mode)
  expect_equal(pred("legacy")$fQ,4.25)
  expect_equal(pred("propagated")$fQ,5)
  args <- list(y=y,p0=.3,model=M,X=matrix(runif(N)),df=.9,dim.df=1,lam=.6,tf.df=.95,
               scale_model=sm,verbose=FALSE,dqlm.ind=TRUE)
  v <- do.call(exdqlmTransferLDVB,c(args,list(n.samp=3,vb_control=list(max_iter=4))))
  b <- do.call(exdqlmTransferMCMC,c(args,list(n.mcmc=4,n.burn=2,init.from.vb=FALSE)))
  expect_equal(v$observation_scale$type,"log")
  expect_equal(b$observation_scale$type,"log")
})

test_that("deterministic level reduces to a static intercept", {
  set.seed(907)
  y <- rnorm(20)
  s <- exal_scale("known",offset=seq(.5,1.5,length.out=20))
  a <- exdqlmLDVB(y,.3,polytrendMod(1,0,1),1,n.samp=6,evolution=matrix(0),
        scale_model=s,dqlm.ind=TRUE,verbose=FALSE,tol=1e-7)
  b <- exalStaticLDVB(y,matrix(1,20),.3,V0=matrix(1),a_sigma=2.1,b_sigma=1.1,
        n.samp=6,scale_model=s,dqlm.ind=TRUE,verbose=FALSE,tol=1e-7)
  expect_equal(as.numeric(a$theta.out$sm),rep(b$qbeta$m,20),tolerance=1e-5)
  expect_equal(as.numeric(a$theta.out$sC),rep(b$qbeta$V,20),tolerance=1e-5)
  expect_output(print(a),"fixed_covariance")
})
