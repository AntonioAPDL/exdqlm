.scale_grid <- function(n,a,b) {
  # For large grids avoid dense eigendecompositions. Newton iteration
  # needs only the positive half of the roots and two Legendre vectors.
  if(n >= 128L) {
    i <- seq_len(ceiling(n/2))
    x <- cos(pi*(i-.25)/(n+.5))
    for(iter in 1:12) {
      lo <- rep(1,length(x)); hi <- x
      for(j in 2:n) {
        tmp <- ((2*j-1)*x*hi-(j-1)*lo)/j
        lo <- hi; hi <- tmp
      }
      deriv <- n*(lo-x*hi)/(1-x*x)
      step <- hi/deriv
      if(max(abs(step)) < 4*.Machine$double.eps) break
      x <- x-step
    }
    if(max(abs(step)) >= 4*.Machine$double.eps)
      stop("Gauss-Legendre root iteration failed")
    w <- (b-a)/((1-x*x)*deriv^2)
    if(n%%2L) x[length(x)] <- 0
    mirror <- rev(seq_len(n%/%2))
    return(cbind(a+(b-a)*(1+c(x,-x[mirror]))/2,c(w,w[mirror])))
  }
 j <- 1:(n-1); M <- matrix(0,n,n); M[cbind(j,j+1)] <- j/sqrt(4*j*j-1)
 E <- eigen(M+t(M),symmetric=TRUE)
 cbind(a+(b-a)*(1+E$values)/2,(b-a)*E$vectors[1,]^2)
}
.scale_logblock <- function(m,C,Z,d,f,W,sm) {
  obj <- function(m,C) {
    a <- drop(Z%*%m); b <- rowSums((Z%*%C)*Z)/2
    sum(log(diag(chol(C))))-(sum((m-sm$mean)*(sm$precision%*%(m-sm$mean)))+sum(sm$precision*C))/2-sum(W*(1.5*a+d*exp(b-a)+f*exp(b+a)))
  }
  stalled <- TRUE
  for(i in 1:40) {
    a <- drop(Z%*%m); b <- rowSums((Z%*%C)*Z)/2
    l <- d*exp(b-a); r <- f*exp(b+a)
    V <- solve(sm$precision+crossprod(Z,W*(l+r)*Z))
    h <- drop(V%*%(crossprod(Z,W*(l-r-1.5))-sm$precision%*%(m-sm$mean)))
    if(max(abs(c(h,V-C)))<1e-9) {stalled <- FALSE; break}
    alpha <- 1
    current <- obj(m,C)
    if (!is.finite(current)) stop("Invalid initial log scale objective")
    while(alpha>1e-9) {
      updated <- obj(m+alpha*h,C+alpha*(V-C))
      if (is.finite(updated) && updated>=current-1e-14*(1+abs(current))) break
      alpha <- alpha/2
    }
    if(alpha<=1e-9) break
    m <- m+alpha*h; C <- C+alpha*(V-C)
  }
  list(m=m,C=C,stalled=stalled)
}
# Coordinate updates with dependent shape and baseline scale.
.scale_vb <- function(y,X,tau,pr,Z,link,offset,W,ig,gfix,sfix,maxit,tol,bd,lp,sm,
               dyn=NULL,init=NULL) {
  cpp <- .scale_backend()=="cpp"
  six <- if(cpp) cpp_scale_six else .scale_six
  logI <- if(cpp) .scale_logI_cpp else function(k,x,y) mapply(.scale_logI,k,x,y)
  repairs <- list()
  scale_stalled <- FALSE
  K <- sm$nodes
  N <- sum(W); p <- ncol(X); b <- numeric(p); d <- numeric(if(link=="fixed")0 else ncol(Z))
  V <- diag(p)
  if(!is.null(init$beta)) b <- as.numeric(init$beta)
  if(link=="affine") d <- mean(sm$bounds)
  if(link=="log") d <- sm$mean
  if(!is.null(init$delta)) d <- as.numeric(init$delta)
  theta <- NULL
  if(!is.null(dyn)) {
    e <- y-dyn$initial
    ee <- e^2+1
  }
  state <- pr$init_vb(); C <- diag(length(d))*.05
  G <- if(is.null(gfix)) rbind(.scale_grid(K,bd[1],0),.scale_grid(K,0,bd[2])) else matrix(c(gfix,1),1)
  g <- G[,1]; A0 <- .scale_abc(g,tau); A <- A0$A; B <- A0$B; H <- A0$H
  logprior <- if(is.null(gfix)) vapply(g,lp,numeric(1)) else 0
  u <- v <- h2 <- rep(1,length(y)); h <- h2*sqrt(2/pi)
  rm <- 1/(rp <- .scale_ratio(d,Z,link,offset)); old <- NULL
  if(link=="affine") {
    J <- .scale_grid(K,sm$bounds[1],sm$bounds[2])
    if(!cpp) R <- 1+outer(Z[,1],J[,1])
  }
  bound <- numeric(); done <- FALSE
  for(i in seq_len(maxit)) {
    if(is.null(dyn)){e <- y-drop(X%*%b); ee <- e^2+rowSums((X%*%V)*X)}
    S <- six(e,ee,u,v,h,h2,rm,rp,W)
    q <- .scale_terms(g,tau,S,N,ig,logprior); k <- q$k; x <- q$x; z <- q$y
    if(is.null(sfix)){
      l <- logI(k,x,z)
      s <- exp(logI(k+1,x,z)-l); si <- (z*s-2*k)/x
    } else { l <- -.5*(x/sfix+z*sfix); s <- sfix; si <- 1/s }
    wg <- .scale_normw(log(G[,2])+q$l+l)
    avg <- function(a) sum(wg*a)
    U <- avg(si/B); V1 <- avg(si*A/B); L <- avg(H/B); T1 <- avg(s*H*H/B)
    M <- avg(si*(2+A*A/B)); K1 <- avg(A*H/B)
    P <- pr$beta_system_vb(state)
    w <- rm*U*u
    if(is.null(dyn)) {
    fac <- .readout_chol(P$Prec+crossprod(X,W*w*X), legacy=FALSE)
    if(!is.null(fac$repair)) repairs[[as.character(i)]] <- fac$repair
    V <- chol2inv(fac$U)
    b <- drop(V%*%(P$h+crossprod(X,W*(w*y-rm*V1-L*h*u))))
    state <- pr$update_vb(state,list(m=b,V=V))
    e <- y-drop(X%*%b); ee <- e^2+rowSums((X%*%V)*X)
    } else {
      theta <- .scale_state(dyn,y-(rm*V1+L*h*u)/w,1/w,FALSE)
      e <- y-theta$signal
      ee <- e^2+theta$variance
    }
    if(cpp) {
      site <- cpp_scale_sites(e,ee,h,h2,rm,rp,c(U,V1,L,T1,M,K1))
      chi <- site$chi; psi <- site$psi; u <- site$u; v <- site$v
      sd <- site$sd; m <- site$m; h <- site$h; h2 <- site$h2
      D <- site$D; f <- site$f; hv <- site$hv; hh <- site$hh
    } else {
      chi <- rm*U*ee-2*L*e*h+rp*T1*h2; psi <- rm*M
      if(!all(chi>0 & psi>0)) stop("Degenerate local GIG site")
      u <- sqrt(psi)/sqrt(chi); v <- 1/u+1/psi
      sd <- 1/sqrt(1+rp*T1*u); m <- sd^2*(L*e*u-K1)
      a <- m/sd
      norm <- stats::pnorm(a,log.p=TRUE)
      mills <- exp(stats::dnorm(a,log=TRUE)-norm)
      h <- m+sd*mills
      h2 <- sd^2+m*h
      hh <- log(sd)+norm+.5*(1-a*mills+log(2)-h2)
      j <- a < -8
      if(any(j)) {
        # Compute small positive moments without subtracting similar terms.
        tail <- 0
        for(r in 24:2) tail <- r/(tail-a[j])
        t <- 1/(tail-a[j])
        h[j] <- sd[j]*t
        h2[j] <- sd[j]^2*tail*t
        hh[j] <- log(sd[j])-log(t-a[j])-.5*log(2*pi)+.5*(1-a[j]*t+log(2)-h2[j])
      }
      hv <- .5*(log(2*pi)-log(psi)+1)
      D <- (M*v+U*ee*u)/2-V1*e; f <- T1*h2*u/2
    }
    if(link=="log") {
      qd <- if(cpp) cpp_scale_logblock(d,C,Z,D,f,W,sm$mean,sm$precision) else
        .scale_logblock(d,C,Z,D,f,W,sm)
      d <- qd$m; C <- qd$C
      names(d) <- colnames(Z)
      dimnames(C) <- if(is.null(colnames(Z))) NULL else list(colnames(Z),colnames(Z))
      scale_stalled <- qd$stalled
      a <- drop(Z%*%d); s2 <- rowSums((Z%*%C)*Z)
      rm <- exp(-a+s2/2); rp <- exp(a+s2/2)
    }
    if(link=="affine") {
      if(cpp) {
        aff <- cpp_scale_affine(Z[,1],D,f,W,J[,1],J[,2])
        wk <- aff$weight; rp <- aff$rp; rm <- aff$rm; elog <- aff$elog
      } else {
        wk <- .scale_normw(log(J[,2])-colSums(W*(1.5*log(R)+D/R+f*R)))
        rp <- drop(R%*%wk); rm <- drop((1/R)%*%wk)
        elog <- sum(W*drop(log(R)%*%wk))
      }
      d <- sum(wk*J[,1])
      C <- matrix(sum(wk*(J[,1]-d)^2))
    }
    # P was built before the prior update. Include the newly committed
    # shrinkage factors so releasing tau cannot pass on stale precision.
    shrink <- switch(pr$type,
      rhs=c(state$eta_tau_hat,state$eta_lambda_hat,state$eta_c_hat,state$Sigma_full),
      rhs_ns=log(c(state$E_inv_tau2,state$E_inv_lambda2,state$E_inv_zeta2,
                   state$E_inv_nu,state$E_inv_xi)), NULL)
    now <- c(b,V,e,ee,d,C,u,v,h,h2,wg,avg(s),avg(si),P$Prec,shrink)
    # Complete ELBO by canceling log-v terms and integrating the log q(s,g)
    # terms analytically using the pre-sweep statistics. New - old kernel
    # difference corrects for updating all other factors during the sweep.
    Sn <- six(e,ee,u,v,h,h2,rm,rp,W)
    qn <- .scale_terms(g,tau,Sn,N,ig,logprior)
    lo <- log(G[,2])+q$l+l
    block <- max(lo)+log(sum(exp(lo-max(lo))))+
      avg(qn$l-q$l-.5*((qn$x-x)*si+(qn$y-z)*s))
    block <- block+if(is.null(sfix)) ig[1]*log(ig[2])-lgamma(ig[1]) else
      ig[2]/sfix-1.5*N*log(sfix)
    # hh combines half-normal log prior, entropy and normal observation constant
    hs <- switch(link,fixed=-1.5*sum(W*log(rp)),
      log=sum(log(diag(chol(C))))+.5*(length(d)+2*sum(log(diag(chol(sm$precision))))-sum((d-sm$mean)*(sm$precision%*%(d-sm$mean)))-sum(sm$precision*C))-1.5*sum(W*drop(Z%*%d)),
      affine=-1.5*elog-sum(ifelse(wk>0,wk*log(wk*diff(sm$bounds)/J[,2]),0)))
    bound[i] <- block+sum(W*(hv+hh-log(pi)/2))+hs+
      if(is.null(dyn)) pr$elbo_vb(state,list(m=b,V=V))+.5*p*(1+log(2*pi))+sum(log(diag(chol(V)))) else theta$neg_kl
    change <- if(is.null(old)) Inf else max(abs(now-old)/(1+abs(old)))
    if(i>=3 && change<tol && abs(bound[i]-bound[i-1])<tol*(1+abs(bound[i-1])) &&
       !scale_stalled && (pr$type=="ridge" || (isTRUE(state$has_post_warmup_tau_update) &&
         isTRUE(state$last_schedule$do_update) && !isTRUE(state$last_schedule$update_tau_only) &&
         !isTRUE(state$gaussian_stalled)))) { done <- TRUE; break }
    old <- now
  }
  list(bound=bound,b=b,V=V,d=d,C=C,g=avg(g),s=avg(s),weights=wg,grid=g,k=k,chi=x,psi=z,
       r=rp,spd_repairs=repairs,scale_stalled=scale_stalled,iter=i,change=change,converged=done,prior=state,theta=theta,
       affine=if(link=="affine") list(nodes=J[,1], weights=wk),
       qv=list(chi=chi,psi=psi,E_v=v,E_inv_v=u),qs=list(mu=m,tau2=sd^2,E_s=h,E_s2=h2),
       xi=list(xi1=U,xi_A=V1,xi_lambda=L,zeta_lam=K1,xi_lambda2=T1,xi_A2=avg(si*A*A/B),xi_siginv=avg(si)))
}
