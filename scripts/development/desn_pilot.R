# Engineering fixture only. Independent static readouts on two fixed nonlinear
# reservoir layers. Linear inverse-grid interpolation and constant end tails.
# This is deliberately small and is not the article's MQ fitting engine.
library(exdqlm)
args <- commandArgs(TRUE)
dest <- args[1]
engine <- match.arg(if(length(args)>1) args[2] else "LDVB",c("LDVB","MCMC"))
dir.create(dest,recursive=TRUE,showWarnings=FALSE)
set.seed(61007)
N <- 520L
y <- numeric(N)
for(i in 4:N) y[i] <- .55*y[i-1]+.7*sin(y[i-3])+(.45+.35*(y[i-2]>0))*rnorm(1)
lev <- c(.05,.25,.5,.75,.95)
leads <- c(1,3,5)
step <- function(S,x) {
  h <- tanh(.45*S[,1]+.6*x)
  cbind(h,tanh(-.5*S[,2]+h))
}
state <- matrix(0,N,2)
for(i in 2:N) state[i,] <- step(state[i-1,,drop=FALSE],y[i-1])
design <- function(S,x) cbind(bias=1,lag=x,h1=S[,1],h2=S[,2])
tr <- 31:300
X <- design(state[tr,],y[tr-1])
# Binary spread predictor available from the preceding two outcomes.
Z <- cbind(high=as.numeric(y[tr-2]>0))
origins <- c(300:429,440:515)
npath <- 128L
U <- array(runif(length(origins)*npath*5),c(npath,5,length(origins)))
ordered <- function(q) {
  for(i in which(rowSums(q[,-1,drop=FALSE]<q[,-ncol(q),drop=FALSE])>0))
    q[i,] <- isoreg(lev,q[i,])$yf
  q
}
results <- list()
for(al in c(TRUE,FALSE)) {
  id <- if(al) "AL" else "exAL"
  fits <- lapply(lev,function(p) {
    common <- list(y=y[tr],X=X,p0=p,al.ind=al,verbose=FALSE,
       scale_model=exal_scale("log",Z=Z,nodes=96))
    if(engine=="LDVB") do.call(exalStaticLDVB,c(common,list(max_iter=1500,n.samp=50,tol=1e-5)))
    else do.call(exalStaticMCMC,c(common,list(n.burn=200,n.mcmc=500)))
  })
  if(engine=="LDVB") {
    flags <- do.call(rbind,lapply(fits,function(f) c(converged=f$converged,
       grid=f$diagnostics$grid_warning,repairs=length(f$diagnostics$spd_repairs))))
    write.csv(data.frame(lev,flags),file.path(dest,paste0(id,"_flags.csv")),row.names=FALSE)
    stopifnot(all(flags[,1]==1),all(flags[,2:3]==0))
  }
  beta <- vapply(fits,function(f) if(engine=="LDVB") f$qbeta$m else colMeans(f$samp.beta),numeric(4))
  simulate <- function(j,delta=0,scaled=FALSE) {
    o <- origins[j]
    S <- state[rep(o+1L,npath),,drop=FALSE]
    v <- rep(y[o],npath)
    paths <- matrix(0,npath,5)
    for(h in 1:5) {
      q <- design(S,v)%*%beta
      iq <- pmax(1e-6,q[,4]-q[,2])
      q <- ordered(q+outer(if(scaled) iq else rep(1,npath),delta+numeric(length(lev))))
      u <- U[,h,j]
      lo <- pmax(1,pmin(4,findInterval(u,lev)))
      a <- pmin(1,pmax(0,(u-lev[lo])/(lev[lo+1]-lev[lo])))
      ix <- cbind(seq_len(npath),lo)
      v <- (1-a)*q[ix]+a*q[cbind(seq_len(npath),lo+1)]
      paths[,h] <- v
      S <- step(S,v)
    }
    d <- exal_path_quantiles(paths[,leads,drop=FALSE],lev,leads,floor_spread=1e-6)
    transform(d,origin=o,training_end=300,target_time=o+horizon,
              available_time=o+horizon,y=y[o+horizon],method_id=id)
  }
  raw <- do.call(rbind,lapply(seq_along(origins),simulate))
  cal <- subset(raw,origin<430)
  test <- subset(raw,origin>=440)
  action <- function(d,method)
    exal_score(exal_calibrate(cal,method,as_of=439,lead_ends=c(1,5)),d,520,TRUE)
  for(m in c("raw","global","standardized","risk"))
    results[[paste(id,m)]] <- transform(action(test,m),variant=m)
  # One-step readout residuals use observed histories, before path simulation.
  idx <- 301:430
  q <- design(state[idx,],y[idx-1])%*%beta
  for(scaled in c(FALSE,TRUE)) {
    r <- if(scaled) pmax(1e-6,q[,4]-q[,2]) else 1
    delta <- vapply(seq_along(lev),function(k)
      quantile((y[idx]-q[,k])/r,lev[k],type=1,names=FALSE),numeric(1))
    d <- do.call(rbind,lapply(which(origins>=440),simulate,delta=delta,scaled=scaled))
    m <- if(scaled) "inside_scaled" else "inside"
    results[[paste(id,m)]] <- transform(action(d,"raw"),variant=m)
  }
}
z <- do.call(rbind,results)
stopifnot(nrow(z)==12*76*15,all(is.finite(z$corrected_loss)))
write.csv(z,file.path(dest,"issued.csv"),row.names=FALSE)
write.csv(aggregate(cbind(corrected_loss,corrected_hit)~method_id+variant+horizon+level,z,mean),
          file.path(dest,"metrics.csv"),row.names=FALSE)
