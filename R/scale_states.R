# Fixed-Q models use an exact Gaussian conditional. Discount Q is recomputed
# from conditional filtering variances and is explicitly an algorithmic fit.
.scale_cov <- function(Q,p,n) {
  if(is.null(Q)) return(NULL)
  if(!is.numeric(Q) || !length(dim(Q)) || !length(Q) ||
     !(identical(dim(Q),c(p,p)) || identical(dim(Q),c(p,p,n))) ||
     any(!is.finite(Q))) stop("Invalid evolution covariance dimensions")
  Q <- array(Q,c(p,p,n))
  for(i in seq_len(n)) {
    M <- matrix(Q[,,i],p)
    if(!isSymmetric(M) || min(eigen(M,symmetric=TRUE,only.values=TRUE)$values) <
       -64*.Machine$double.eps*p*max(abs(M)))
      stop("Evolution covariance must be symmetric positive semidefinite")
  }
  Q
}

.scale_root <- function(V) {
  a <- eigen((V+t(V))/2,symmetric=TRUE)
  if(min(a$values)< -1e-9*max(abs(a$values))) stop("Indefinite state covariance")
  tcrossprod(sweep(a$vectors,2,sqrt(pmax(0,a$values)),"*"),a$vectors)
}

.scale_state <- function(dyn,z,noise,draw) {
  if(length(z)!=sum(dyn$obs) || length(noise)!=length(z) ||
     any(!is.finite(z)) || any(!is.finite(noise)) || any(noise<=0))
    stop("Invalid Gaussian observations or noise")
  theta <- if(.scale_backend()=="cpp") cpp_scale_state(dyn,z,noise) else
    .scale_state_R(dyn,z,noise)
  # Evidence minus expected log sites equals negative path KL, even with
  # deterministic transitions. Use smoothed expectations before drawing.
  theta$neg_kl <- theta$logZ-sum(stats::dnorm(z,theta$signal,sqrt(noise),log=TRUE)-
                                 theta$variance/(2*noise))
  if(draw) {
    theta$path <- .scale_path(theta)
    theta$signal <- colSums(dyn$F*theta$path)[dyn$obs]
  }
  theta
}

.scale_state_R <- function(dyn,z,noise) {
  F <- dyn$F; n <- ncol(F); p <- nrow(F); G <- dyn$G
  y <- v <- rep(NA_real_,n); y[dyn$obs] <- z; v[dyn$obs] <- noise
  m <- a <- matrix(0,p,n); C <- R <- array(0,c(p,p,n))
  root <- lag <- J <- W <- R
  I <- diag(p)
  prev <- dyn$model$m0; V <- dyn$model$C0
  err <- rep(NA_real_,n); logZ <- 0
  for(i in seq_len(n)) {
    g <- matrix(G[,,i],p)
    pred <- drop(g%*%prev)
    P <- g%*%V%*%t(g)
    W[,,i] <- if(is.null(dyn$Q)) dyn$D*P else matrix(dyn$Q[,,i],p)
    r <- (P+t(P))/2+matrix(W[,,i],p)
    R[,,i] <- r; a[,i] <- pred
    if(!is.na(y[i])) {
      f <- F[,i]; h <- drop(r%*%f); s <- sum(h*f)+v[i]
      if(!is.finite(s) || s<=0) stop("Nonpositive forecast variance")
      e <- y[i]-sum(pred*f)
      err[i] <- e/sqrt(s)
      logZ <- logZ+stats::dnorm(e,0,sqrt(s),log=TRUE)
      prev <- pred+h*(e/s)
      K <- h/s
      A <- I-tcrossprod(K,f)
      V <- A%*%r%*%t(A)+v[i]*tcrossprod(K)
      V <- (V+t(V))/2
    } else {
      prev <- pred; V <- r
    }
    m[,i] <- prev; C[,,i] <- V
  }
  sm <- m; S <- C
  root[,,n] <- .scale_root(matrix(C[,,n],p))
  if(n>1) for(i in (n-1L):1L) {
    r <- matrix(R[,,i+1],p); V <- matrix(C[,,i],p)
    # Moore-Penrose inverse on deterministic state subspaces
    E <- eigen(r,symmetric=TRUE)
    l <- E$values
    take <- l>max(l)*p*.Machine$double.eps
    l[!take] <- 0; l[take] <- 1/l[take]
    B <- V%*%t(matrix(G[,,i+1],p))%*%tcrossprod(sweep(E$vectors,2,l,"*"),E$vectors)
    J[,,i] <- B
    sm[,i] <- m[,i]+B%*%(sm[,i+1]-a[,i+1])
    lag[,,i] <- B%*%matrix(S[,,i+1],p)
    A <- I-B%*%matrix(G[,,i+1],p)
    cond <- A%*%V%*%t(A)+B%*%matrix(W[,,i+1],p)%*%t(B)
    cov <- cond+matrix(lag[,,i],p)%*%t(B)
    S[,,i] <- (cov+t(cov))/2
    root[,,i] <- .scale_root(cond)
  }
  theta <- list(sm=sm,sC=S,fm=m,fC=C,lag=lag,J=J,root=root,
                standard.forecast.errors=err)
  signal <- colSums(F*sm)
  variance <- vapply(seq_len(n),function(i)
    sum(F[,i]*(matrix(S[,,i],p)%*%F[,i])),numeric(1))
  theta$variance <- pmax(0,variance[dyn$obs])
  theta$signal <- signal[dyn$obs]
  theta$logZ <- logZ
  theta
}

.scale_path <- function(theta) {
  x <- theta$sm; n <- ncol(x); p <- nrow(x)
  normals <- matrix(stats::rnorm(p*n),p,n)
  if(.scale_backend()=="cpp")
    return(cpp_scale_path(x,theta$J,theta$root,normals))
  for(i in n:1L) {
    if(i<n) x[,i] <- x[,i]+matrix(theta$J[,,i],p)%*%(x[,i+1]-theta$sm[,i+1])
    x[,i] <- x[,i]+matrix(theta$root[,,i],p)%*%normals[,n+1L-i]
  }
  x
}

.scale_dynamic <- function(y,model,df,dim.df,sm,Q,tau,PriorSigma,PriorGamma,
                           engine,n,gfix,sfix,initial=NULL,prefit=NULL,init=NULL,
                           slice_width=.1,...) {
  y <- as.numeric(y); N <- length(y); p <- length(model$m0)
  if(length(tau)!=1 || !is.finite(tau) || tau<=0 || tau>=1)
    stop("p0 must be strictly between zero and one")
  if(!is.null(PriorSigma) && (!is.list(PriorSigma) ||
     !all(c("a_sig","b_sig")%in%names(PriorSigma))))
    stop("PriorSigma must be a list containing a_sig and b_sig")
  if(any(!is.finite(df)) || any(df<=0 | df>1) || any(dim.df<1) ||
     any(dim.df!=as.integer(dim.df))) stop("Invalid discount blocks")
  D <- make_df_mat(df,dim.df,p)
  if(!is.null(Q) && any(df!=1)) stop("Use unit discounts with explicit evolution")
  Q <- .scale_cov(Q,p,N)
  if(nrow(model$FF)!=p || !ncol(model$FF)%in%c(1,N) ||
     !all(dim(model$GG)[1:2]==p) || !length(model$GG)%in%c(p*p,p*p*N) ||
     any(!is.finite(c(model$FF,model$GG,model$m0,model$C0)))) stop("Invalid dynamic design")
  F <- model$FF <- matrix(model$FF,p,N)
  G <- model$GG <- array(model$GG,c(p,p,N))
  obs <- !is.na(y)
  if(!any(obs)) stop("No observed responses")
  sm <- .scale_setup(sm,N)
  full <- sm
  if(!is.null(sm$Z) && qr(cbind(1,sm$Z[obs,,drop=FALSE]))$rank!=ncol(sm$Z)+1L)
    stop("Scale design loses rank on observed rows")
  if(!is.null(prefit)) {
    # Require a compatible prefix, conditional law and evolution schedule.
    keys <- c("type","offset","Z","support","bounds","mean","precision")
    same <- function(x,y) isTRUE(all.equal(x,y,tolerance=0))
    if(!is.exdqlmLDVB(prefit) || !isTRUE(prefit$converged) ||
       !same(prefit$y,y) || !same(prefit$p0,tau) || !same(prefit$model,model) ||
       !same(prefit$evolution,Q) || !same(prefit$df,df) || !same(prefit$dim.df,dim.df) ||
       !all(vapply(keys,function(k) same(prefit$observation_scale[[k]],full[[k]]),logical(1))) ||
       !same(prefit$gam.init,gfix) || !same(prefit$sig.init,sfix))
      stop("Expected a converged LDVB scale fit with matching prefix, model and scale")
    if(!is.null(sm$Z)) init$delta <- prefit$observation_scale$q$m
    if(is.null(gfix) && is.null(init$gamma)) init$gamma <- prefit$qsiggam$gamma_mean
    if(is.null(sfix) && is.null(init$sigma)) init$sigma <- prefit$qsiggam$sigma_mean
  }
  if(!is.null(sm$Z)) sm$Z <- sm$Z[obs,,drop=FALSE]
  if(!is.null(sm$offset)) sm$offset <- sm$offset[obs]
  if(is.null(initial)) initial <- rep(0,N)
  if(length(initial)!=N || any(!is.finite(initial))) stop("Invalid initial signal")
  dyn <- list(model=model,y=y,obs=obs,F=F,G=G,D=D,Q=Q,df=df,dim.df=dim.df,
              initial=initial[obs],full=full,slice_width=slice_width)
  ig <- if(is.null(PriorSigma)) c(2.1,1.1) else c(PriorSigma$a_sig,PriorSigma$b_sig)
  bd <- c(L.fn(tau),U.fn(tau))
  ans <- .scale_fit(y[obs],matrix(1,sum(obs),1),tau,sm,engine,n,ig,
             .static_beta_prior_make("ridge",1,0,matrix(1)),bd,
             lp=.scale_lp(bd,PriorGamma),gfix=gfix,sfix=sfix,dyn=dyn,init=init,...)
  if(!is.null(prefit))
    ans$warm_start <- list(converged=TRUE,iter=prefit$iter,source="vb_init_fit")
  if(engine=="MCMC") ans$diagnostics$slice_width <- slice_width
  ans
}

.scale_dynamic_output <- function(out,dyn,fit,engine,n) {
  F <- dyn$F; p <- nrow(F); N <- ncol(F)
  out$X <- out$qbeta <- out$case_weights <- NULL
  out$y <- dyn$y; out$model <- dyn$model; out$df <- dyn$df; out$dim.df <- dyn$dim.df
  out$evolution <- dyn$Q
  out$diagnostics$state_backend <- .scale_backend()
  out$diagnostics$n_observed <- sum(dyn$obs)
  out$diagnostics$evolution <- if(is.null(dyn$Q)) "algorithmic_discount" else "fixed_covariance"
  out$observed <- dyn$obs
  sm <- out$observation_scale
  sm$Z <- dyn$full$Z; sm$offset <- dyn$full$offset
  out$observation_scale <- sm
  Z <- .scale_new(sm,if(sm$type=="known") sm$offset else sm$Z,N)
  theta <- fit$theta
  if(engine=="LDVB") {
    out$diagnostics$error_summary <- "conditional standardized errors at variational sites, retrospective"
    path <- array(0,c(p,N,n))
    for(i in seq_len(n)) path[,,i] <- .scale_path(theta)
  } else {
    path <- fit$path
    expand_obs <- function(z) {
      if(is.null(z)) return(NULL)
      a <- matrix(NA_real_,n,N)
      a[,dyn$obs] <- as.matrix(z)
      coda::as.mcmc(a)
    }
    out$samp.vts <- expand_obs(out$samp.v)
    out$samp.sts <- expand_obs(out$samp.s)
    out$diagnostics$error_summary <- "mean conditional standardized errors, retrospective"
    # Terminal filtering and smoothing coincide. Use empirical terminal moments.
    term <- matrix(path[,N,],p,n)
    theta$fm[,N] <- rowMeans(term)
    if(n>1) theta$fC[,,N] <- stats::cov(t(term))
    theta$sm <- matrix(rowMeans(matrix(path,p*N,n)),p,N)
    if(n>1) for(i in seq_len(N)) theta$sC[,,i] <- stats::cov(t(matrix(path[,i,],p,n)))
  }
  out$theta.out <- theta[c("sm","sC","fm","fC","standard.forecast.errors")]
  # Compatibility key. See diagnostics$error_summary for the statistic.
  out$map.standard.forecast.errors <- theta$standard.forecast.errors
  out$samp.theta <- path
  pred <- matrix(0,N,n)
  for(i in seq_len(n)) pred[,i] <- rexal(N,out$p0,colSums(F*matrix(path[,,i],p)),
    as.numeric(out$samp.sigma[i])*.scale_draw(sm,Z,i),as.numeric(out$samp.gamma[i]))
  out$samp.post.pred <- pred
  class(out) <- .exdqlm_fit_class(paste0("exdqlm",engine))
  out
}
