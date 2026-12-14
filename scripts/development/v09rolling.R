# Rscript scripts/development/v09rolling.R OUTPUT 20 [unix workers]
# Paired forecast pilot. Seeds and all model choices fixed before evaluation.
library(exdqlm)
options(exdqlm.scale_backend="cpp")
args <- commandArgs(TRUE)
dest <- args[1]; M <- as.integer(args[2]); stopifnot(M>=2)
dir.create(dest,showWarnings=FALSE,recursive=TRUE)
H <- c(1,3,5,10,20); tau <- .3
origins <- c(80,87,94,101,108,115)
N <- max(origins)+max(H)
draws <- 399L
gfilter <- function(y,R,Q,drift=0) {
  # Scalar Gaussian local level, theta0 ~ N(0,1)
  a <- numeric(length(y)); p <- a
  m <- 0; V <- 1; ll <- 0
  for(i in seq_along(y)) {
    v <- V+Q; d <- v+R[i]; e <- y[i]-m-drift[i]
    ll <- ll+log(d)+e^2/d
    a[i] <- m <- m+drift[i]+v/d*e
    p[i] <- V <- v*R[i]/d
  }
  list(nll=ll/2,m=m,V=V,filter=a)
}
season <- function(t) cbind(sin(2*pi*t/12),cos(2*pi*t/12))
issue <- function(series,origin,delay,id) {
  n <- origin-delay; lead <- H+delay; idx <- seq_len(n)
  y <- series[idx]
  # Fit all preprocessing to the available prefix. Fit harmonic terms
  # alongside a trend but subtract the seasonal component only.
  harmonics <- lm.fit(cbind(1,idx,season(idx)),y)$coef[3:4]
  seasonal <- function(t) drop(season(t)%*%harmonics)
  u <- y-seasonal(idx)
  back <- seasonal(n+lead)
  Q <- .02
  score <- function(name,q,ok=TRUE,it=NA_integer_,gm=NA_real_,err="") {
    data.frame(id,origin,training_end=n,h=H,method=name,ok,it,shape_ess=gm,q=q+back,error=err)
  }
  # Gaussian state benchmark fits the observation variance by ML.
  fitgauss <- function(v) gfilter(u,rep(v,n),Q,rep(0,n))
  v <- optimize(function(r) fitgauss(r)$nll,c(1e-5,30))$minimum
  g <- fitgauss(v)
  base <- score("Gaussian",g$m+qnorm(tau)*sqrt(g$V+lead*Q+v))
  # Iterated Gaussian AR with unconstrained OLS; finite-horizon predictions.
  ar <- lm.fit(cbind(1,u[-n]),u[-1])
  phi <- ar$coef[2]; intercept <- ar$coef[1]
  mu <- phi^lead*u[n]+intercept*cumsum(phi^(0:(max(lead)-1)))[lead]
  sd <- sqrt(mean(ar$residuals^2)*cumsum(phi^(2*(0:(max(lead)-1))))[lead])
  alt <- score("AR",mu+sd*qnorm(tau))
  estimate <- function(al) {
    lab <- if(al) "AL" else "exAL"
    tryCatch({
      set.seed(964000+id*200+origin)
      fit <- exdqlmLDVB(u,tau,polytrendMod(1,0,1),1,dqlm.ind=al,
        scale_model=exal_scale(nodes=64),evolution=matrix(Q),n.samp=draws,
        vb_control=list(max_iter=500,tol=1e-5),verbose=FALSE)
      fc <- predict(fit,n,max(lead),matrix(1),matrix(1),future_evolution=matrix(Q),
         joint_path=TRUE,return.draws=TRUE,seed=980000+id*200+origin)
      score(lab,fc$predictive_quantile[lead],
            isTRUE(fit$converged) && !isTRUE(fit$diagnostics$grid_warning),fit$iter,
            fit$diagnostics$shape_node_ess)
    },error=function(e) score(lab,NA_real_,FALSE,err=conditionMessage(e)))
  }
  rbind(base,alt,estimate(TRUE),estimate(FALSE))
}
world <- function(id) {
  set.seed(960000+id)
  # Random walk with seasonal mean, periodic variance and an unknown
  # jump in the state. The exact score oracle knows the jump and schedules.
  t <- seq_len(N); drift <- 1.1*(t==101)
  Q <- .025; R <- exp(.5*cos(2*pi*t/12))
  S <- drop(season(t)%*%c(.55,.35))
  state <- rnorm(1)+cumsum(drift+rnorm(N,sd=sqrt(Q)))
  y <- state+S+sqrt(R)*rnorm(N)
  delay <- if(id%%2==0) 2 else 0
  do.call(rbind,lapply(origins,function(o) {
    p <- issue(y,o,delay,id)
    n <- o-delay
    if(id<=2) {
      changed <- y; changed[(n+1):N] <- rev(y[(n+1):N])+500
      stopifnot(identical(p,issue(changed,o,delay,id)))
    }
    j <- p$h+o; idx <- seq_len(n)
    true <- gfilter(y[idx]-S[idx],R[idx],Q,drift[idx])
    m <- true$m+cumsum(drift)[j]-cumsum(drift)[n]+S[j]
    s <- sqrt(true$V+Q*(j-n)+R[j])
    a <- (p$q-m)/s; e <- y[j]-p$q
    cbind(p,delay=delay,history_seed=960000+id,mean=m,sd=s,
      truth=m+qnorm(tau)*s,y=y[j],error_q=p$q-m-qnorm(tau)*s,
      hit=as.numeric(e<=0),loss=e*(tau-(e<0)),
      excess=s*(dnorm(a)+a*(pnorm(a)-tau)-dnorm(qnorm(tau))),
      prob_abs=abs(pnorm(a)-tau),postbreak=j>=101)
  }))
}
workers <- if(length(args)>2) as.integer(args[3]) else 1L
stopifnot(workers >= 1)
z <- do.call(rbind,parallel::mclapply(seq_len(M),function(i) {
  tmp <- world(i); cat("Completed",i,"histories\n");flush.console();tmp
},mc.cores=workers,mc.preschedule=FALSE,mc.set.seed=FALSE))
z$paired <- as.logical(ave(as.numeric(z$ok),z$id,z$origin,z$h,FUN=min))
write.csv(z,file.path(dest,"issued.csv"),row.names=FALSE)
print(table(z$method,z$ok))
stopifnot(nrow(z)==M*length(origins)*length(H)*4,
          min(z$excess,na.rm=TRUE)>-1e-9,all(z$training_end==z$origin-z$delay))
# Hold common complete histories and retain the failure panel separately.
ids <- tapply(z$paired,z$id,all)
d <- subset(z,id %in% which(ids))
stopifnot(nrow(d)>0)
u <- aggregate(cbind(loss,hit,excess,error_q,prob_abs)~id+delay+method+h,d,mean)
write.csv(u,file.path(dest,"series.csv"),row.names=FALSE)
add <- function(x) {
  e <- x$excess[x$method=="exAL"]-x$excess[x$method=="AL"]
  stopifnot(all(x$id[x$method=="AL"]==x$id[x$method=="exAL"]))
  data.frame(h=x$h[1],delay=x$delay[1],worlds=length(e),delta=mean(e),
      mcse=sd(e)/sqrt(length(e)))
}
a <- do.call(rbind,lapply(split(u,interaction(u$h,u$delay,drop=TRUE)),add))
write.csv(a,file.path(dest,"paired.csv"),row.names=FALSE)
print(a)
