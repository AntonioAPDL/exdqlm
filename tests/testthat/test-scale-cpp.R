test_that("the native scale kernels are registered and consume no hidden RNG", {
  old <- options(exdqlm.scale_backend="auto")
  on.exit(options(old),add=TRUE)
  expect_identical(.scale_backend(),"cpp")
  options(exdqlm.scale_backend="invalid")
  expect_error(.scale_backend(),"scale_backend")
  set.seed(137)
  x <- c(0,1e-16,.2,5,1e6); y <- rev(x)+1e-4
  a <- .scale_drawV(x,y)
  after <- .Random.seed
  set.seed(137)
  b <- .scale_drawV_cpp(x,y)
  expect_equal(a,b,tolerance=1e-12)
  expect_identical(after,.Random.seed)
  expect_error(cpp_scale_vdraw(x,y,1,rep(.1,5)),"length")
  expect_error(cpp_scale_logI(-4,c(1,2),1),"length")
  expect_error(cpp_scale_logf(c(1,2),0,.3,.3),"observation scale")
  expect_error(cpp_scale_affine(1,1,1,1,-1,1),"support")
})

test_that("scaled Bessel, centered integration and large-order GIG agree", {
  x <- c(1e-4,400,1e14,.02,1,25)
  y <- c(1e-12,.01,1e-13,375,.0002,0)
  for(k in c(-2.5,-123.7,-128,-751,-8001)) {
    a <- mapply(.scale_logI,k,x,y)
    b <- .scale_logI_cpp(k,x,y)
    expect_lt(max(abs(a-b)/(1+abs(a))),1e-10)
  }
  expect_error(cpp_scale_logI(1,1,0),"Improper")
})

test_that("native exAL density and sufficient statistics match direct R sums", {
  set.seed(29)
  e <- c(0,-1e-9,1e-9,rnorm(25))
  n <- length(e)
  r <- exp(seq(-1,1,length.out=n))
  for(g in c(-.3,-1e-9,0,1e-9,.9))
    expect_equal(cpp_scale_logf(e,r,g,.3),.scale_logf(e,r,g,.3),tolerance=1e-10)
  for(g in c(-.99,.99)) {
    # Near a shape boundary b^2/2 and log Phi(-b) would cancel.
    mass <- 2*pnorm(-abs(g))*exp(g^2/2)
    tau <- if(g<0) 1-mass*(1-1e-10) else mass*(1-1e-10)
    expect_true(all(is.finite(cpp_scale_logf(e,r,g,tau))))
  }
  v <- rexp(n); h <- abs(rnorm(n)); W <- rexp(n)
  a <- .scale_six(e,e^2,1/v,v,h,h^2,1/r,r,W)
  b <- cpp_scale_six(e,e^2,1/v,v,h,h^2,1/r,r,W)
  expect_equal(unname(a),b,tolerance=1e-12)
  expect_error(cpp_scale_six(e,e^2,1/v,v,h,h^2,1/r,r,W[-1]),"length")
})

test_that("truncated moments are stable deep in the negative tail", {
  e <- c(-1e3,-1e5)
  a <- cpp_scale_sites(e,e^2+1,rep(0,2),rep(1,2),rep(1,2),rep(1,2),
                       c(1,0,1,1,1,1e6))
  expect_true(all(is.finite(a$hh)))
  expect_equal(a$h*(-a$m)/a$sd^2,rep(1,2),tolerance=1e-8)
  expect_equal(a$h2*(-a$m)^2/a$sd^4,rep(2,2),tolerance=1e-8)
})

test_that("weighted structured sweeps agree across scale backends", {
  old <- options(exdqlm.scale_backend="R")
  on.exit(options(old),add=TRUE)
  set.seed(989)
  x <- seq(-1,1,length.out=14)
  X <- cbind(1,x); y <- x + rnorm(length(x))
  designs <- list(exal_scale("log",Z=cbind(x,x^2),nodes=12),
                  exal_scale("affine",Z=cbind(x),support=c(-1,1),bounds=c(-.8,.8),nodes=12))
  for(sm in designs) {
    run <- function(backend) {
      options(exdqlm.scale_backend=backend)
      set.seed(51)
      exalStaticLDVB(y,X,.3,scale_model=sm,case_weights=seq(.3,1.7,length.out=14),
                     n.samp=4,max_iter=10,verbose=FALSE)
    }
    a <- run("R"); b <- run("cpp")
    expect_equal(a$qbeta,b$qbeta,tolerance=1e-7)
    expect_equal(a$misc$elbo,b$misc$elbo,tolerance=1e-7)
    expect_equal(a$qsiggam,b$qsiggam,tolerance=1e-7)
    expect_equal(a$observation_scale$q,b$observation_scale$q,tolerance=1e-7)
    expect_equal(a$qv,b$qv,tolerance=1e-7)
    expect_equal(a$qs,b$qs,tolerance=1e-7)
  }
})

test_that("short fixed-shape Gibbs and marginal chains agree under shared inputs", {
  old <- options(exdqlm.scale_backend="R")
  on.exit(options(old),add=TRUE)
  x <- seq(-1,1,length.out=12)
  run <- function(backend,w) {
    options(exdqlm.scale_backend=backend)
    set.seed(83)
    exalStaticMCMC(sin(3*x),cbind(1,x),.3,scale_model=exal_scale("log",Z=cbind(x)),
                   fixed_gamma=.6,fixed_sigma=.4,case_weights=w,
                   n.mcmc=8,n.burn=3,verbose=FALSE)
  }
  for(w in list(NULL,1+x*.4)) {
    a <- run("R",w)
    after <- .Random.seed
    b <- run("cpp",w)
    expect_identical(after,.Random.seed)
    expect_equal(a$samp.beta,b$samp.beta,tolerance=1e-7)
    expect_equal(a$observation_scale$draws,b$observation_scale$draws,tolerance=1e-7)
  }
})

test_that("far-tail truncated normals preserve a positive excess", {
  set.seed(183)
  x <- .scale_drawH(rep(-1e8,4000),rep(1,4000))
  expect_true(all(is.finite(x) & x>0))
  expect_lt(abs(mean(x)*1e8-1),6/sqrt(length(x)))
})
