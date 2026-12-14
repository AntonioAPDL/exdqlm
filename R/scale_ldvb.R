.scale_grid <- function(n,a,b) {
 j <- 1:(n-1); M <- matrix(0,n,n); M[cbind(j,j+1)] <- j/sqrt(4*j*j-1)
 E <- eigen(M+t(M),symmetric=TRUE)
 cbind(a+(b-a)*(1+E$values)/2,(b-a)*E$vectors[1,]^2)
}
.scale_logblock <- function(m,C,Z,d,f,W,sm) {
  obj <- function(m,C) {
    a <- drop(Z%*%m); b <- rowSums((Z%*%C)*Z)/2
    sum(log(diag(chol(C))))-(sum((m-sm$mean)*(sm$precision%*%(m-sm$mean)))+sum(sm$precision*C))/2-sum(W*(1.5*a+d*exp(b-a)+f*exp(b+a)))
  }
  for(i in 1:40) {
    a <- drop(Z%*%m); b <- rowSums((Z%*%C)*Z)/2
    l <- d*exp(b-a); r <- f*exp(b+a)
    V <- solve(sm$precision+crossprod(Z,W*(l+r)*Z))
    h <- drop(V%*%(crossprod(Z,W*(l-r-1.5))-sm$precision%*%(m-sm$mean)))
    if(max(abs(c(h,V-C)))<1e-9) break
    alpha <- 1
    while(obj(m+alpha*h,C+alpha*(V-C))<obj(m,C) && alpha>1e-9) alpha <- alpha/2
    m <- m+alpha*h; C <- C+alpha*(V-C)
  }
  list(m=m,C=C)
}
# Coordinate updates with dependent shape and baseline scale.
.scale_vb <- function(y,X,tau,pr,Z,link,offset,W,ig,gfix,sfix,maxit,tol,bd,lp,sm,
               dyn=NULL,init=NULL) {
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
  if(link=="affine") { J <- .scale_grid(K,sm$bounds[1],sm$bounds[2]); R <- 1+outer(Z[,1],J[,1]) }
  bound <- numeric(); done <- FALSE
  for(i in seq_len(maxit)) {
    if(is.null(dyn)){e <- y-drop(X%*%b); ee <- e^2+rowSums((X%*%V)*X)}
    S <- .scale_six(e,ee,u,v,h,h2,rm,rp,W)
    q <- .scale_terms(g,tau,S,N,ig,logprior); k <- q$k; x <- q$x; z <- q$y
    if(is.null(sfix)){
      l <- mapply(.scale_logI,k,x,z)
      s <- exp(mapply(.scale_logI,k+1,x,z)-l); si <- (z*s-2*k)/x
    } else { l <- -.5*(x/sfix+z*sfix); s <- sfix; si <- 1/s }
    wg <- .scale_normw(log(G[,2])+q$l+l)
    avg <- function(a) sum(wg*a)
    U <- avg(si/B); V1 <- avg(si*A/B); L <- avg(H/B); T1 <- avg(s*H*H/B)
    M <- avg(si*(2+A*A/B)); K1 <- avg(A*H/B)
    P <- pr$beta_system_vb(state)
    w <- rm*U*u
    if(is.null(dyn)) {
    V <- chol2inv(chol(P$Prec+crossprod(X,W*w*X)))
    b <- drop(V%*%(P$h+crossprod(X,W*(w*y-rm*V1-L*h*u))))
    state <- pr$update_vb(state,list(m=b,V=V))
    e <- y-drop(X%*%b); ee <- e^2+rowSums((X%*%V)*X)
    } else {
      theta <- .scale_state(dyn,y-(rm*V1+L*h*u)/w,1/w,FALSE)
      e <- y-theta$signal
      ee <- e^2+theta$variance
    }
    chi <- rm*U*ee-2*L*e*h+rp*T1*h2; psi <- rm*M
    stopifnot(all(chi>0))
    u <- sqrt(psi/chi); v <- 1/u+1/psi
    sd <- 1/sqrt(1+rp*T1*u); m <- sd^2*(L*e*u-K1)
    h <- m+sd*exp(stats::dnorm(m/sd,log=TRUE)-stats::pnorm(m/sd,log.p=TRUE))
    h2 <- sd^2+m*h
    D <- (M*v+U*ee*u)/2-V1*e; f <- T1*h2*u/2
    if(link=="log") {
      qd <- .scale_logblock(d,C,Z,D,f,W,sm); d <- qd$m; C <- qd$C
      a <- drop(Z%*%d); s2 <- rowSums((Z%*%C)*Z)
      rm <- exp(-a+s2/2); rp <- exp(a+s2/2)
    }
    if(link=="affine") {
      wk <- .scale_normw(log(J[,2])-colSums(W*(1.5*log(R)+D/R+f*R)))
      d <- sum(wk*J[,1]); rp <- drop(R%*%wk); rm <- drop((1/R)%*%wk)
      C <- matrix(sum(wk*(J[,1]-d)^2))
    }
    now <- c(b,V,e,ee,d,C,u,v,h,h2,wg,avg(s),avg(si),P$Prec)
    # Complete ELBO by canceling log-v terms and integrating the log q(s,g)
    # terms analytically using the pre-sweep statistics. New - old kernel
    # difference corrects for updating all other factors during the sweep.
    Sn <- .scale_six(e,ee,u,v,h,h2,rm,rp,W)
    qn <- .scale_terms(g,tau,Sn,N,ig,logprior)
    lo <- log(G[,2])+q$l+l
    block <- max(lo)+log(sum(exp(lo-max(lo))))+
      avg(qn$l-q$l-.5*((qn$x-x)*si+(qn$y-z)*s))
    block <- block+if(is.null(sfix)) ig[1]*log(ig[2])-lgamma(ig[1]) else
      ig[2]/sfix-1.5*N*log(sfix)
    hv <- .5*log(2*pi/psi)-sqrt(chi*psi)+.5*(chi*u+psi*v)
    hh <- log(sd)+stats::pnorm(m/sd,log.p=TRUE)+.5*(1-m*(h-m)/sd^2)+log(2)/2-h2/2
    # hh combines half-normal log prior, entropy and normal observation constant
    hs <- switch(link,fixed=-1.5*sum(W*log(rp)),
      log=sum(log(diag(chol(C))))+.5*(length(d)+2*sum(log(diag(chol(sm$precision))))-sum((d-sm$mean)*(sm$precision%*%(d-sm$mean)))-sum(sm$precision*C))-1.5*sum(W*drop(Z%*%d)),
      affine=-1.5*sum(W*drop(log(R)%*%wk))-sum(ifelse(wk>0,wk*log(wk*diff(sm$bounds)/J[,2]),0)))
    bound[i] <- block+sum(W*(hv+hh-log(pi)/2))+hs+
      if(is.null(dyn)) pr$elbo_vb(state,list(m=b,V=V))+.5*p*(1+log(2*pi))+sum(log(diag(chol(V)))) else theta$neg_kl
    change <- if(is.null(old)) Inf else max(abs(now-old)/(1+abs(old)))
    if(i>=3 && change<tol && abs(bound[i]-bound[i-1])<tol*(1+abs(bound[i-1])) &&
       (pr$type=="ridge" || isTRUE(state$has_post_warmup_tau_update))) { done <- TRUE; break }
    old <- now
  }
  list(bound=bound,b=b,V=V,d=d,C=C,g=avg(g),s=avg(s),weights=wg,grid=g,k=k,chi=x,psi=z,
       r=rp,iter=i,change=change,converged=done,prior=state,theta=theta,
       affine=if(link=="affine") list(nodes=J[,1], weights=wk),
       qv=list(chi=chi,psi=psi,E_v=v,E_inv_v=u),qs=list(mu=m,tau2=sd^2,E_s=h,E_s2=h2),
       xi=list(xi1=U,xi_A=V1,xi_lambda=L,zeta_lam=K1,xi_lambda2=T1,xi_A2=avg(si*A*A/B),xi_siginv=avg(si)))
}
