test_that("ridge prior precision and expected log density include the prior mean", {
  V <- matrix(c(3,.5,.5,1), 2)
  b <- c(.7,-.5)
  v <- list(m=c(.2,.4),V=matrix(c(.4,-.1,-.1,.3),2))
  pr <- .static_beta_prior_make("ridge", 2, b, V)
  for (s in list(pr$beta_system_vb(NULL), pr$beta_system_mcmc(NULL))) {
    expect_equal(s$Prec %*% V, diag(2), tolerance=1e-12)
    expect_equal(drop(V %*% s$h), b)
  }
  # Four cubature points reproduce all quadratic expectations exactly.
  L <- sqrt(2)*chol(v$V)
  Z <- sweep(rbind(L,-L), 2, v$m-b)
  ref <- -log(2*pi)-log(det(V))/2-mean(rowSums((Z%*%solve(V))*Z))/2
  expect_equal(pr$elbo_vb(NULL, v), ref, tolerance=1e-12)
})

test_that("slab aliases and RHS_NS inverse moments respect supplied scale units", {
  expect_equal(.static_parse_beta_prior_controls(list(s=3))$s2,9)
  expect_equal(.static_parse_beta_prior_controls(list(s=3),"rhs_ns")$b_zeta,18)
  expect_error(.static_parse_beta_prior_controls(list(s=-2)), "positive")
  pr <- .static_beta_prior_make("rhs_ns",3,numeric(3),diag(3),
    list(init_tau=.25,init_lambda=c(1,3,.5),init_c2=4))
  st <- pr$init_vb()
  expect_equal(st$E_inv_tau2,16)
  expect_equal(st$E_inv_lambda2,c(1,1/9,4))
  expect_equal(st$E_inv_zeta2,.25)
  expect_equal(pr$beta_system_vb(st)$prec_diag[-1],16*c(1/9,4)+.25)
})

test_that("pseudo-observation Gibbs draws agree with the conditional rates", {
  pr <- .static_beta_prior_make("rhs_ns",3,numeric(3),diag(3),
    list(init_tau=.6, tau0=.3, a_zeta=2.5, b_zeta=1.2), mcmc_burn=0L)
  st <- pr$init_mcmc()
  beta <- c(9,.6,-.25)
  set.seed(627)
  ans <- pr$update_mcmc(st,beta)
  set.seed(627)
  ig <- function(a,b) 1/stats::rgamma(1,shape=a,rate=b)
  for(j in 2:3) {
    lam <- ig(1,1+beta[j]^2/(2*.6^2))
    expect_equal(ans$lambda2[j],lam)
    expect_equal(ans$nu[j],ig(1,1+1/lam))
  }
  tau <- ig(1.5, 1+sum(beta[2:3]^2/ans$lambda2[2:3])/2)
  expect_equal(ans$tau2,tau)
  expect_equal(ans$xi,ig(1,1/.3^2 + 1/tau))
  expect_equal(ans$zeta2,ig(3.5,1.2+sum(beta[2:3]^2)/2))
  expect_false(ans$freeze_tau)
  expect_equal(ans$E_inv_tau2,1/ans$tau2)
  expect_equal(ans$E_inv_lambda2,1/ans$lambda2)
  expect_equal(ans$E_inv_zeta2,1/ans$zeta2)
})

test_that("normalized RHS log target has the normalizer and transformed priors", {
  ctrl <- .static_parse_beta_prior_controls(list(tau0=.8,nu=3,s=2))
  B <- c(1, .6, .1)
  f <- function(z) {
    a <- exp(z[1:2]); t <- exp(z[3]); b <- exp(z[4])
    P <- (a*t)^(-2) + 1/b
    sum(stats::dnorm(sqrt(B[-1]),sd=1/sqrt(P),log=TRUE))+
      sum(stats::dcauchy(a,log=TRUE))+stats::dcauchy(t,scale=.8,log=TRUE)+
      stats::dgamma(1/b,1.5,rate=6,log=TRUE)+sum(z[1:3])-z[4]
  }
  g <- function(z) .static_rhs_obj_eta(c(0,z[1:2]),z[3],z[4],B,ctrl)
  a <- c(-.7,.2,.15,-.13)
  b <- c(.6,-.4,.25,.4)
  expect_equal(f(a)-f(b),g(a)-g(b),tolerance=1e-10)
  h <- .static_rhs_hess_active(c(0,a[1:2]),a[3],a[4],B,ctrl)
  expect_equal(numDeriv::hessian(f,a),h$H,tolerance=2e-6)
  pr <- .static_beta_prior_make("rhs",3,numeric(3),diag(3),list(tau0=.8,nu=3,s=2))
  st <- pr$init_vb()
  st$eta_lambda_hat <- c(0,a[1:2])
  st$eta_tau_hat <- a[3]
  st$eta_c_hat <- a[4]
  z <- pr$update_vb(st,list(m=numeric(3),V=diag(B)))
  for(j in 1:2) {
    opt <- stats::optimize(function(x) f(replace(a,j,x)),c(-15,15),
                           maximum=TRUE,tol=1e-10)
    expect_equal(z$eta_lambda_hat[j+1],opt$maximum,tolerance=1e-6)
  }
})

test_that("full Gaussian RHS derivatives include all log-scale covariance terms", {
  for(fixed in c(FALSE,TRUE)) {
    ctrl <- .static_parse_beta_prior_controls(
      list(rhs_vb="gaussian",s2=1.5,tau0=.4,zeta2_fixed=if(fixed) 2))
    m <- c(-.3,.1,-.4,if(!fixed) .3)
    S <- .14*diag(length(m))+.04
    b <- c(.52,.23)
    f <- function(z,V) .static_rhs_gaussian_eval(z,V,b,ctrl,FALSE)$value
    obj <- .static_rhs_gaussian_eval(m,S,b,ctrl)
    expect_equal(numDeriv::grad(function(z) f(z,S),m),obj$dm,tolerance=1e-6)
    dS <- obj$dS+solve(S)/2
    for(j in seq_along(m)) for(i in 1:j) {
      H <- 0*S
      H[i,j] <- H[j,i] <- 1
      expect_equal((f(m,S+H*1e-5)-f(m,S-H*1e-5))/2e-5,sum(H*dS),tolerance=1e-6)
    }
  }
})

test_that("full Gaussian RHS is ascent with exact lognormal precision moments", {
  pr <- .static_beta_prior_make("rhs",3,numeric(3),diag(3),
      list(rhs_vb="gaussian",tau0=.7,freeze_tau_iters=0,zeta2_fixed=4))
  st <- pr$init_vb()
  q <- list(m=c(0,1.1,.15),V=diag(c(.1,.04,.02)))
  prev <- pr$elbo_vb(st,q)
  for(i in 1:8) {
    st <- pr$update_vb(st,q)
    cur <- pr$elbo_vb(st,q)
    expect_true(cur >= prev-1e-10)
    prev <- cur
  }
  j <- 2:3
  C <- st$Sigma_full
  expect_equal(C[5,],rep(0,5))
  expect_false(st$gaussian_stalled)
  for(k in j) {
    a <- c(0,0,0,-2,0)
    a[k] <- -2
    prec <- .25 + exp(sum(a*c(st$eta_lambda_hat,st$eta_tau_hat,st$eta_c_hat)) +
                      drop(crossprod(a,C%*%a))/2)
    expect_equal(pr$beta_system_vb(st)$prec_diag[k],prec)
  }
})

test_that("Gaussian softplus quadrature agrees with independent integration", {
  m <- c(-1,.25,2.4)
  v <- c(.1,.5,.9)
  ref <- vapply(seq_along(m),function(i) {
    stats::integrate(function(z)
      log1p(exp(m[i]+sqrt(v[i])*z))*stats::dnorm(z),-12,12,rel.tol=1e-12)$value
  },numeric(1))
  expect_equal(.static_rhs_softplus(m,v)$value,ref,tolerance=1e-9)
})

test_that("indefinite curvature reports a shift and returns an SPD covariance", {
  M <- matrix(c(1,1.3,1.3,1),2)
  inv <- .static_rhs_inv_spd_with_jitter(M,1e-16)
  expect_true(inv$jitter > .3)
  expect_silent(chol(inv$inv))
  expect_equal((M+diag(inv$jitter,2))%*%inv$inv,diag(2),tolerance=1e-7)
})

test_that("intercept-only shrinkage integrates unused scales", {
  for(t in c("rhs","rhs_ns")) {
    pr <- .static_beta_prior_make(t,1L,0,matrix(1),
      list(init_c2=4,intercept_prec=2))
    q <- list(m=.7,V=matrix(.25))
    z <- pr$update_vb(pr$init_vb(),q)
    expect_equal(pr$elbo_vb(z,q),-.5*log(pi)-.7^2-.25,tolerance=1e-9)
    expect_true(z$has_post_warmup_tau_update)
    expect_equal(pr$beta_system_vb(z)$prec_diag,2)
  }
})
