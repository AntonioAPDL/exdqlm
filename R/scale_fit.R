# A single refit specification fixes the prior and engine across case weights.
.scale_lp <- function(bd, prior) {
  force(bd); force(prior)
  function(g) .gamma_log_prior_trunc_t(g, bd, prior)
}

.scale_fit <- function(y, X, tau, sm, engine, n, ig, pr, bd, lp=NULL, W=NULL,
                       gfix=NULL,sfix=NULL,burn=0,thin=1,maxit=300,tol=1e-6,
                       init=NULL,callback=NULL,dyn=NULL,warm=FALSE,collapse=TRUE,
                       verbose=FALSE,slice_width=.4) {
  start <- proc.time()[3]
  backend <- .scale_backend()
  .scale_count(n); .scale_count(burn,0); .scale_count(thin); .scale_count(maxit)
  if(!length(y) || !ncol(X) || any(!is.finite(y)) || any(!is.finite(X)) ||
     length(tau)!=1 || !is.finite(tau) || tau<=0 || tau>=1 ||
     length(ig)!=2 || any(!is.finite(ig)) || min(ig)<=0 ||
     length(bd)!=2 || any(!is.finite(bd)) || bd[1]>=0 || bd[2]<=0 ||
     length(tol)!=1 || !is.finite(tol) || tol<=0) stop("Invalid observations, prior, bounds or tolerance")
  # Legacy endpoints use uniroot's default tolerance. Refine only for the
  # opt-in engines so that quadrature nodes and slice proposals stay legal.
  left <- stats::uniroot(function(g) log_g(g)-log1p(-tau),c(-1000,0),tol=1e-11)$root
  right <- stats::uniroot(function(g) log_g(g)-log(tau),c(0,1000),tol=1e-11)$root
  if(bd[1]<left-1.3e-4 || bd[2]>right+1.3e-4)
    stop("Shape bounds exceed exAL support")
  bd <- c(max(left,bd[1]),min(right,bd[2]))
  if(!is.null(gfix) && (length(gfix)!=1 || !is.finite(gfix) || gfix<=bd[1] || gfix>=bd[2]))
    stop("Fixed gamma outside support")
  if(!is.null(sfix)) { .scale_positive(sfix); if(length(sfix)!=1) stop("Expected one baseline scale") }
  if(is.null(lp)) lp <- .scale_lp(bd,NULL)
  sm <- .scale_setup(sm,length(y))
  if(!is.null(init)) {
    if(!is.list(init) || any(!names(init)%in%c("beta","delta","gamma","sigma")) ||
       (length(init)>0 && is.null(names(init))) || anyDuplicated(names(init)) ||
       !all(vapply(init,is.numeric,logical(1))) || any(!is.finite(unlist(init))) ||
       (!is.null(init$sigma) && (length(init$sigma)!=1 || init$sigma<=0)) ||
       (!is.null(init$gamma) && (length(init$gamma)!=1 || init$gamma<=bd[1] || init$gamma>=bd[2])) ||
       (!is.null(init$beta) && length(init$beta)!=ncol(X)) ||
       (!is.null(init$delta) && (is.null(sm$Z) || length(init$delta)!=ncol(sm$Z))) ||
       (!is.null(init$delta) && sm$type=="affine" &&
        (init$delta<sm$bounds[1] || init$delta>sm$bounds[2])))
      stop("Invalid scale-engine initialization")
    if(engine=="LDVB" && (!is.null(init$gamma) || !is.null(init$sigma)))
      stop("Initialize the structured factor through beta and delta only")
  }
  if(is.null(W)) W <- rep(1,length(y))
  if(!is.numeric(W) || !is.null(dim(W)) || !is.finite(sum(W)) || length(W)!=length(y) || any(!is.finite(W)) || min(W)<0 ||
     !any(W>0)) stop("Invalid case weights")
  if(any(W==0)) {
    keep <- W>0
    X <- X[keep,,drop=FALSE]; y <- y[keep]; W <- W[keep]
    if(!is.null(sm$Z)) sm$Z <- sm$Z[keep,,drop=FALSE]
    if(!is.null(sm$offset)) sm$offset <- sm$offset[keep]
  }
  vb <- engine=="LDVB"
  p <- ncol(X)
  link <- if(sm$type %in% c("constant","known")) "fixed" else sm$type
  offset <- if(sm$type=="known") as.numeric(sm$offset) else rep(1,length(y))
  args <- list(y=y,X=X,tau=tau,pr=pr,Z=sm$Z,link=link,offset=offset,W=W,ig=ig,
               gfix=gfix,sfix=sfix,bd=bd,lp=lp,sm=sm,dyn=dyn,init=init)
  al <- isTRUE(gfix==0)
  out <- list(y=y,X=X,p0=tau,dqlm.ind=al,n.burn=burn,n.mcmc=if(!vb)n,
              n.samp=n,thin=thin,case_weights=W,fix.gamma=!is.null(gfix),
              fix.sigma=!is.null(sfix),gam.init=gfix,sig.init=sfix)
  if(is.null(dyn)) {
    out$scale_refit <- list(y=y,X=X,tau=tau,sm=sm,engine=engine,n=n,ig=ig,pr=pr,bd=bd,
                            lp=lp,gfix=gfix,sfix=sfix,burn=burn,thin=thin,maxit=maxit,
                            tol=tol,init=init,warm=warm,collapse=collapse,slice_width=slice_width)
  }
  if(verbose) message(engine," / ",sm$type," scale (",backend,")")
  if(vb || warm) {
    fit <- do.call(.scale_vb,c(args,list(maxit=maxit,tol=tol)))
    # A stationary objective can still correspond to a single occupied node.
    support_size <- function(a) min(
      if (is.null(gfix)) 1/sum(a$weights^2) else Inf,
      if (link=="affine") 1/sum(a$affine$weights^2) else Inf)
    spread <- function(a) {
      v <- c(if (is.null(gfix)) sum(a$weights*(a$grid-a$g)^2),
             if (link=="affine") a$C[1,1])
      log(pmax(v, .Machine$double.xmin))/2
    }
    refinement <- NULL
    if(!is.null(sm$node_tol) && (is.null(gfix) || link=="affine")) {
      # Refit from the same start to distinguish grid drift from extra iterations.
      moments <- function(a) c(a$b,a$V,a$d,a$C,a$s,a$g,unlist(a$xi),a$theta$sm,a$theta$sC)
      location <- function(a) if (is.null(dyn)) drop(X %*% a$b) else a$theta$signal
      response_sd <- stats::sd(y, na.rm=TRUE)
      if (!is.finite(response_sd) || response_sd <= 0) response_sd <- 1
      repeat {
        prev_ok <- isTRUE(fit$converged) && support_size(fit) >= 2
        prev_signal <- location(fit)
        prev_g <- fit$g
        prev <- moments(fit)
        prev_sd <- spread(fit)
        sm$nodes <- min(sm$max_nodes,2*sm$nodes)
        args$sm <- sm
        fit <- do.call(.scale_vb,c(args,list(maxit=maxit,tol=tol)))
        g_shift <- if (is.null(gfix)) abs(fit$g-prev_g)/exp(spread(fit)[1]) else 0
        signal_shift <- max(abs(location(fit)-prev_signal))/response_sd
        err <- max(abs(moments(fit)-prev)/(1+abs(prev)),abs(spread(fit)-prev_sd),
                   g_shift,signal_shift)
        refinement <- rbind(refinement,data.frame(nodes=sm$nodes,error=err,iter=fit$iter,node_ess=support_size(fit),
          previous_resolved=prev_ok,shape_shift_sd=g_shift,readout_shift_sd=signal_shift))
        if((prev_ok && err <= sm$node_tol && support_size(fit)>=2) || sm$nodes>=sm$max_nodes) break
      }
      if(!prev_ok || err>sm$node_tol || support_size(fit)<2) fit$converged <- FALSE
    }
    if(!vb) {
      args$init <- utils::modifyList(list(beta=fit$b,delta=fit$d,sigma=fit$s,gamma=fit$g),
                                    if(is.null(init)) list() else init)
      out$warm_start <- list(converged=fit$converged,iter=fit$iter)
    }
  }
  if(vb) {
    state <- fit$prior
    out$qbeta <- list(m=fit$b,V=fit$V)
    out$qv <- fit$qv
    if(!al) out$qs <- fit$qs
    out$iter <- fit$iter; out$converged <- fit$converged
    out$misc <- list(elbo=fit$bound,p0=tau,p=p,n=length(y),bounds=bd)
    out$qsiggam <- list(gamma_mean=fit$g,sigma_mean=fit$s,xi=fit$xi,
                         factorization=if(!is.null(sfix)) "fixed_sigma" else if(al)"IG" else "structured_qgamma_qsigma_given_gamma",
                         structured=list(grid=data.frame(gamma=fit$grid,weight=fit$weights,
                           k=fit$k,chi=fit$chi,psi=fit$psi)))
    out$diagnostics <- list(elbo=fit$bound,change=fit$change,
                            objective=if((pr$type=="rhs" && identical(pr$controls$rhs_vb,"laplace_delta")) || (!is.null(dyn) && is.null(dyn$Q)))
                              "proxy" else "quadrature", nodes=sm$nodes)
    out$diagnostics$refinement <- refinement
    out$diagnostics$grid_warning <- support_size(fit)<2 ||
      (!is.null(refinement) && (!prev_ok || err>sm$node_tol))
    if(verbose && out$diagnostics$grid_warning)
      message("Under-resolved quadrature. Increase nodes or enable node_tol with larger max_nodes.")
    out$diagnostics$spd_repairs <- fit$spd_repairs
    out$diagnostics$scale_stalled <- fit$scale_stalled
    out$diagnostics$shape_node_ess <- if(is.null(gfix)) 1/sum(fit$weights^2) else NA_real_
    out$diagnostics$affine_node_ess <- if(link=="affine") 1/sum(fit$affine$weights^2) else NA_real_
    if(al) out$qsig <- list(E_sigma=fit$s,E_invsigma=fit$xi$xi_siginv)
    sm$q <- list(m=fit$d,V=fit$C,affine=fit$affine)
    sm$draws <- switch(link,log=sweep(matrix(stats::rnorm(n*length(fit$d)),n)%*%chol(fit$C),2,fit$d,"+"),
      affine=matrix(sample(fit$affine$nodes,n,TRUE,fit$affine$weights),n),fixed=NULL)
    ids <- sample.int(length(fit$weights),n,TRUE,fit$weights)
    g <- fit$grid[ids]
    s <- if(is.null(sfix)) vapply(ids,function(j)
      .scale_drawS(fit$k,fit$chi[j],fit$psi[j]),numeric(1)) else rep(sfix,n)
    if(is.null(dyn)) b <- sweep(matrix(stats::rnorm(n*p),n)%*%chol(fit$V),2,fit$b,"+")
  } else {
    fit <- do.call(.scale_mc,c(args,list(n=n,burn=burn,thin=thin,callback=callback,collapse=collapse,slice_width=slice_width)))
    state <- fit$state
    b <- fit$draws[,seq_len(p),drop=FALSE]
    last <- ncol(fit$draws)
    if(last>p+2) sm$draws <- fit$draws[,seq.int(p+1,last-2),drop=FALSE]
    g <- fit$draws[,last-1]; s <- fit$draws[,last]
    out$diagnostics <- list(kernel=fit$kernel)
    if(!is.null(fit$v)) {
      out$samp.v <- coda::as.mcmc(fit$v)
      if(!al) out$samp.s <- coda::as.mcmc(fit$h)
    }
    if(!is.null(fit$shrink)) {
      out$samp.lambda <- fit$shrink[,seq_len(p),drop=FALSE]
      out$samp.tau <- fit$shrink[,p+1]; out$samp.c2 <- fit$shrink[,p+2]
    }
  }
  out$diagnostics$backend <- backend
  out$diagnostics$backend_requested <- getOption("exdqlm.scale_backend","auto")
  if(backend=="R" && out$diagnostics$backend_requested=="auto")
    out$diagnostics$fallback <- "Native entry points absent"
  out$observation_scale <- sm
  out$samp.sigma <- coda::as.mcmc(s)
  out$samp.gamma <- coda::as.mcmc(g)
  if(is.null(dyn)) {
    out$samp.beta <- coda::as.mcmc(b)
    out$beta_prior <- list(type=pr$type,controls=pr$controls,state=state,
                             summary=if(vb) pr$summary_vb(state) else pr$summary_mcmc(state,b[n,]))
    if(vb && isTRUE(out$beta_prior$summary$collapse_flag)) out$converged <- FALSE
    if(vb && pr$type!="ridge") .static_rhs_maybe_warn_collapse(out$beta_prior$summary,pr$controls)
    class(out) <- .exal_static_fit_class(paste0("exalStatic",engine))
  } else out <- .scale_dynamic_output(out,dyn,fit,engine,n)
  out$run.time <- unname(proc.time()[3]-start)
  out
}
