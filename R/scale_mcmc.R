# Augmented Gibbs for unit mass, marginal posterior slices for weighted data.
.scale_mc <- function(y,X,tau,pr,Z,link,offset,W,ig,gfix,sfix,n,burn,thin,bd,lp,sm,
               dyn=NULL,init=NULL,callback=NULL,collapse=TRUE,slice_width=.4) {
  if(!is.null(dyn$slice_width)) slice_width <- dyn$slice_width
  if(length(slice_width)!=1L || !is.finite(slice_width) || slice_width<=0) stop("Invalid slice width")
  cpp <- .scale_backend()=="cpp"
  logf <- if(cpp) cpp_scale_logf else .scale_logf
  six <- if(cpp) cpp_scale_six else .scale_six
  logI <- if(cpp) .scale_logI_cpp else .scale_logI
  drawV <- if(cpp) .scale_drawV_cpp else .scale_drawV
  marginal <- any(W!=1)
  if(marginal && !is.null(dyn)) stop("Use forecast calibration for dynamic data")
  N <- length(y); p <- ncol(X); b <- numeric(p); d <- numeric(if(link=="fixed")0 else ncol(Z))
  if(link=="affine") d <- mean(sm$bounds)
  if(link=="log") d <- sm$mean
  if(!is.null(init$beta)) b <- as.numeric(init$beta)
  if(!is.null(init$delta)) d <- as.numeric(init$delta)
  if(length(b)!=p || length(d)!=if(link=="fixed") 0 else ncol(Z)) stop("Invalid start dimension")
  state <- pr$init_mcmc()
  path <- theta <- NULL
  if(!is.null(dyn)) path <- array(0,c(nrow(dyn$F), ncol(dyn$F), n))
  g <- if(is.null(gfix)) 0 else gfix; s <- if(is.null(sfix)) 1 else sfix
  if(is.null(gfix) && !is.null(init$gamma)) g <- init$gamma
  if(is.null(sfix) && !is.null(init$sigma)) s <- init$sigma
  if (!is.finite(s) || s<=0 || g<=bd[1] || g>=bd[2]) stop("Invalid initial gamma or sigma")
  Vdraw <- Hdraw <- if(!marginal) matrix(0,n,N)
  shrink <- if(pr$type!="ridge") matrix(0,n,p+2)
  h <- v <- rep(1,N); out <- matrix(0,n,p+length(d)+2)
  for(i in seq_len(n*thin+burn)) {
    sys <- pr$beta_system_mcmc(state); P <- sys$Prec
    r <- .scale_ratio(d,Z,link,offset); t <- s*r
    ll <- function(B=b,D=d,G=g,S=s) {
      scale <- S*.scale_ratio(D,Z,link,offset)
      if(any(!is.finite(scale) | scale<=0)) return(-Inf)
      sum(W*logf(y-drop(X%*%B),scale,G,tau))
    }
    if(marginal) {
      for(j in seq_along(b)) b[j] <- .scale_sl(b[j],function(a){
        B <- replace(b,j,a); ll(B)+sum(B*sys$h)-sum(B*(P%*%B))/2},w=.3)
      if(is.null(gfix)) g <- .scale_sl(g,function(a) ll(G=a)+lp(a),slice_width,lower=bd[1],upper=bd[2])
      if(is.null(sfix)) s <- exp(.scale_sl(log(s),function(a) ll(S=exp(a))-ig[1]*a-ig[2]*exp(-a),.25))
      fd <- function(D) ll(D=D)
    } else {
      a <- .scale_abc(g,tau); A <- a$A; H <- a$H; B <- a$B
      w <- 1/(B*t*v)
      if(is.null(dyn)) {
      C <- chol(P+crossprod(X,w*X))
      b <- drop(backsolve(C,forwardsolve(t(C),sys$h+crossprod(X,w*(y-A*v-t*H*h)))+stats::rnorm(p)))
      e <- y-drop(X%*%b)
      } else {
        theta <- .scale_state(dyn,y-A*v-t*H*h,1/w,TRUE)
        e <- y-theta$signal
      }
      v <- drawV((e-t*H*h)^2/(B*t),(2+A*A/B)/t)
      sd <- 1/sqrt(1+t*H^2/(B*v)); m <- sd^2*H*(e-A*v)/(B*v)
      if(!isTRUE(gfix==0)) h <- .scale_drawH(m,sd)
      S <- six(e,e^2,1/v,v,h,h*h,1/r,r,rep(1,N))
      tg <- function(a) .scale_terms(a,tau,S,N,ig,if(is.null(gfix)) lp(a) else 0)
      if(is.null(gfix)) g <- .scale_sl(g,function(a) {
        q <- tg(a); q$l+if(is.null(sfix) && collapse) logI(q$k,q$x,q$y) else -q$x/(2*s)-q$y*s/2
      },slice_width,lower=bd[1],upper=bd[2])
      q <- tg(g)
      if(is.null(sfix)) s <- .scale_drawS(q$k,q$x,q$y)
      a <- .scale_abc(g,tau); D0 <- (v+(e-a$A*v)^2/(2*a$B*v))/s; E <- s*a$H^2*h^2/(2*a$B*v)
      fd <- function(D) {
        rr <- .scale_ratio(D,Z,link,offset)
        if(any(!is.finite(rr) | rr<=0)) return(-Inf)
        -sum(1.5*log(rr)+D0/rr+rr*E)
      }
    }
    for(j in seq_along(d)) d[j] <- .scale_sl(d[j],function(a) {
      D <- replace(d,j,a)
      fd(D)-if(link=="log") sum((D-sm$mean)*(sm$precision%*%(D-sm$mean)))/2 else 0
    },
                                      .15,lower=if(link=="log") -Inf else sm$bounds[1],upper=if(link=="log") Inf else sm$bounds[2])
    state <- pr$update_mcmc(state,b)
    if(is.function(callback)) callback(list(event="iteration",iter=i,total_iter=n*thin+burn,sigma=s,gamma=g))
    if(i>burn && (i-burn)%%thin==0) {
      j <- (i-burn)%/%thin
      out[j,] <- c(b,d,g,s)
      if(!marginal) {Vdraw[j,] <- v; Hdraw[j,] <- h}
      if(!is.null(dyn)) {
        path[,,j] <- theta$path
        # Combine within-conditional and between-conditional variances.
        if(j==1) {
          fm <- theta$fm
          fC <- theta$fC
          errors <- theta$standard.forecast.errors
        } else {
          diff_m <- theta$fm-fm
          fm <- fm+diff_m/j
          fC <- fC+(theta$fC-fC)/j
          for(ti in seq_len(ncol(fm)))
            fC[,,ti] <- fC[,,ti]+((j-1)/j^2)*tcrossprod(diff_m[,ti])
          errors <- errors+(theta$standard.forecast.errors-errors)/j
        }
      }
      if(!is.null(shrink)) shrink[j,] <- c(state$lambda,state$tau,state$c2)
    }
  }
  if(!is.null(dyn)) {
    theta$fm <- fm
    theta$fC <- fC
    theta$standard.forecast.errors <- errors
  }
  list(draws=out,theta=theta,path=path,v=Vdraw,h=Hdraw,shrink=shrink,state=state,
       kernel=if(marginal) "marginal_slice" else if(!is.null(gfix)) "fixed_shape" else
         if(collapse && is.null(sfix)) "collapsed_slice" else "slice")
}
