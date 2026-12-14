test_that("distribution inversion expands brackets and respects both log tails", {
  for (tau in c(.01,.3,.5,.99)) {
    shapes <- c(0,-1e-8,1e-8,.9999*get_gamma_bounds(tau))
    for (g in shapes) {
      lp <- c(-700,-32,-5,-1,log(.99))
      for (lower in c(TRUE,FALSE)) {
        q <- qexal(lp,tau,gamma=g,log.p=TRUE,lower.tail=lower)
        expect_equal(pexal(q,tau,gamma=g,log.p=TRUE,lower.tail=lower),lp,tolerance=1e-8)
        expect_true(all(is.finite(dexal(q,tau,gamma=g,log=TRUE))))
      }
      expect_equal(pexal(0,tau,gamma=g),tau,tolerance=2e-9)
    }
  }
  expect_error(qexal(.1,log.p=TRUE),"probability")
  expect_error(pexal(1,.3,gamma=get_gamma_bounds(.3)[1]),"bounds")
  expect_equal(pexal(c(-Inf,Inf)),c(0,1))
  expect_true(qexal(.95,.05,gamma=.7)>5)
})

test_that("independent probability convolution agrees in both tails", {
  for (g in c(-.3,.5)) {
    a <- .scale_abc(g,.4)
    for (q in c(-2,0,2)) {
      cdf <- function(u) {
        z <- q-a$H*u
        2*stats::dnorm(u)*ifelse(z<0,a$p*exp((1-a$p)*z),1-(1-a$p)*exp(-a$p*z))
      }
      parts <- sort(unique(c(0,max(0,q/a$H),12)))
      ref <- sum(vapply(seq_len(length(parts)-1),function(i)
        stats::integrate(cdf,parts[i],parts[i+1],rel.tol=1e-11)$value,numeric(1)))
      expect_equal(pexal(q,.4,gamma=g),ref,tolerance=1e-9)
    }
  }
})

test_that("adaptive node refinement and static warm starts have explicit diagnostics", {
  set.seed(34)
  x <- seq(-1,1,length.out=30)
  X <- cbind(1,x); y <- x+rnorm(30)
  sm <- exal_scale("log",Z=cbind(x),nodes=16,node_tol=.005,max_nodes=128)
  fit <- exalStaticLDVB(y,X,.3,scale_model=sm,n.samp=6,verbose=FALSE)
  expect_true(fit$converged)
  expect_gt(fit$diagnostics$nodes,16)
  expect_true(fit$diagnostics$backend %in% c("R","cpp"))
  expect_lte(utils::tail(fit$diagnostics$refinement$error,1),.005)
  mc <- function(y) exalStaticMCMC(y,X,.3,scale_model=sm,n.burn=2,n.mcmc=6,
                                  init.from.vb=TRUE,vb_init_fit=fit,verbose=FALSE)
  expect_equal(nrow(mc(y)$samp.beta),6)
  expect_error(mc(y+1),"compatible")
  bad <- exal_scale(nodes=8,max_nodes=16,node_tol=1e-15)
  a <- exalStaticLDVB(y,X,.3,scale_model=bad,n.samp=4,verbose=FALSE)
  expect_false(a$converged)
  expect_error(exal_scale(nodes=16,max_nodes=16,node_tol=.01),"max_nodes")
})

test_that("prediction and scale summaries use aligned posterior indices", {
  set.seed(722)
  x <- seq(-1,1,length.out=16)
  f <- exalStaticMCMC(x+rnorm(16),cbind(1,x),.3,
    scale_model=exal_scale("log",Z=cbind(x)),al.ind=TRUE,n.burn=4,n.mcmc=10,verbose=FALSE)
  expect_equal(predict(f),exal_quantile(f))
  z <- exal_scale_summary(f,rows=c(4,7),return.draws=TRUE)
  expect_equal(z$draws[1,],as.numeric(f$samp.sigma)*exp(x[4]*f$observation_scale$draws[,1]))
  expect_equal(z$scale$mean,rowMeans(z$draws))
  expect_equal(rownames(z$coefficients),"x")
  expect_error(exal_scale_summary(f,rows=c(1,1)),"rows")
  expect_equal(nrow(exal_scale_summary(f,cbind(x=.1))$relative),1)
  expect_error(predict(f,future_scales=3),"Unknown")
})

test_that("a coarse but stationary tail grid is flagged", {
  set.seed(747)
  x <- seq(-1,1,length.out=1000)
  a <- .scale_abc(.8,.05)
  r <- 1+.4*x
  y <- 1+2*x+.25*r*(rexp(1000,a$p)-rexp(1000,1-a$p)+a$H*abs(rnorm(1000)))
  f <- exalStaticLDVB(y,cbind(1,x),.05,fixed_sigma=.25,
    scale_model=exal_scale("known",offset=r,nodes=48),
    b0=c(1,2),V0=diag(2),n.samp=2,verbose=FALSE)
  expect_true(f$diagnostics$grid_warning)
})
