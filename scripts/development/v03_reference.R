# Analytic integration over the inverse gamma scale followed by scalar
# integration of the Gaussian-prior coefficient, split at each data kink.
library(exdqlm)
args <- commandArgs(TRUE)
dest <- args[1]
dir.create(dest,showWarnings=FALSE,recursive=TRUE)
workers <- as.integer(args[2])
here <- dirname(normalizePath(sub("^--file=","",grep("^--file=",commandArgs(),value=TRUE)[1])))
split_chains <- function(x) {
  h <- nrow(x)%/%2L
  cbind(x[seq_len(h),,drop=FALSE],x[nrow(x)-h+seq_len(h),,drop=FALSE])
}
score <- function(x) {
  matrix(qnorm((rank(x)-3/8)/(length(x)+1/4)),nrow(x))
}
vplus <- function(x) {
  w <- mean(apply(x,2,var))
  c(W=w, V=(1-1/nrow(x))*w+var(colMeans(x)))
}
rhat <- function(x) {
  u <- vplus(x)
  unname(sqrt(u[2]/u[1]))
}
ess <- function(x) {
  n <- nrow(x)
  v <- vplus(x)
  ac <- apply(x,2,function(z) as.numeric(acf(z,lag.max=n-1,type="covariance",plot=FALSE)$acf))
  rho <- 1-(v[1]-rowMeans(ac))/v[2]
  rho[1] <- 1
  a <- seq(1,n-1,2)
  pair <- rho[a]+rho[a+1L]
  idx <- which(pair<=0)
  if(length(idx)) pair <- head(pair,idx[1]-1L)
  length(x)/max(-1+2*sum(cummin(pair)),1/log10(length(x)))
}
diagnose <- function(mat) {
  x <- split_chains(mat)
  z <- score(x)
  h <- max(rhat(z),rhat(score(abs(x-median(x)))))
  tail_ess <- min(vapply(c(.05,.95),function(p) ess(1*(x<=quantile(x,p))),numeric(1)))
  data.frame(mean=mean(mat),sd=sd(mat),rank_rhat=h,bulk_ess=ess(z),
             tail_ess=tail_ess,mean_mcse=sd(mat)/sqrt(ess(x)))
}
y <- c(-1.1,-.5,-.21,.15,.61,.8,1.15,1.4,1.8)
r <- seq(.65,1.35,length.out=length(y))
W <- c(.6,1.15,.1,0,2.4,1,.35,1.7,1.7)
N <- if(length(args)>2) as.integer(args[3]) else 8000L
run <- function(id) {
  p <- c(.05,.5,.95)[(id-1)%%3+1]
  mode <- (id-1)%/%3
  w <- if(mode==2) W else rep(1,length(y))
  a <- 3+sum(w)
  rate <- function(b) 1+sum(w*pmax((y-b)*p,(y-b)*(p-1))/r)
  fixed <- mode==0
  kern <- function(b) dnorm(b,0,2,log=TRUE)+if(fixed) -rate(b)/.4 else -a*log(rate(b))
  peak <- optimize(kern,range(y),maximum=TRUE)$objective
  cut <- c(-Inf,y,Inf)
  integ <- function(f,up=Inf) sum(mapply(function(l,h) if(l>=up) 0 else
    integrate(Vectorize(function(z) exp(kern(z)-peak)*f(z)),l,min(up,h),
      abs.tol=1e-12,rel.tol=1e-10)$value,head(cut,-1),tail(cut,-1)))
  one <- function(z) 1
  mass <- integ(one)
  bq <- function(v) uniroot(function(z) integ(one,z)/mass-v,c(-20,20),tol=1e-9)$root
  cdf <- function(b) {
    k <- if(b>0) 1-p else p
    E <- if(fixed) exp(-abs(b)*k/.4) else (1+abs(b)*k/rate(b))^(-a)
    if(b>0) p*E else 1-(1-p)*E
  }
  ref <- c(beta=integ(identity)/mass,predCDF=integ(cdf)/mass,
    if(!fixed)c(sigma=integ(rate)/mass/(a-1)))
  betaQ <- sapply(c(.025,.5,.975),bq)
  chains <- lapply(1:4,function(i){
    set.seed(914000+id*10+i)
    f <- exalStaticMCMC(y,matrix(1,length(y)),p,V0=matrix(4),al.ind=TRUE,
       a_sigma=3,b_sigma=1,scale_model=exal_scale("known",offset=r),
       case_weights=w, fixed_sigma=if(fixed).4,init=list(beta=i-2.5,sigma=.2*i),
       n.burn=2000,n.mcmc=N,verbose=FALSE)
    b <- as.numeric(f$samp.beta); s <- as.numeric(f$samp.sigma)
    if(fixed) stopifnot(all(s==.4))
    P <- ifelse(b>0,p*exp(pmin(0,-b*(1-p)/s)),1-(1-p)*exp(pmin(0,b*p/s)))
    cbind(beta=b,predCDF=P,sigma=s)
  })
  do.call(rbind,lapply(names(ref), function(v) {
    b <- sapply(chains,function(z)z[,v])
    d <- diagnose(b)
    qs <- if(v=="beta") as.numeric(quantile(b,c(.025,.5,.975)))-betaQ else rep(NA,3)
    data.frame(id,p,mode=c("fixed","unknown","fractional")[mode+1],
      parameter=v,reference=ref[v],d,z=(d$mean-ref[v])/d$mean_mcse,
      q025_gap=qs[1],median_gap=qs[2],q975_gap=qs[3],
      precision=with(d,rank_rhat<1.01 & bulk_ess>1000 & tail_ess>400 & mean_mcse<.02*sd))
  }))
}
ids <- if(length(args)>3) as.integer(args[-(1:3)]) else 1:9
a <- parallel::mclapply(ids,function(i){
  d <- run(i)
  write.csv(d,file.path(dest,paste0("case",i,".csv")),row.names=FALSE);d
},mc.cores=workers,mc.preschedule=FALSE)
stopifnot(all(vapply(a,is.data.frame,logical(1))))
d <- do.call(rbind,a)
write.csv(d,file.path(dest,"reference.csv"),row.names=FALSE)
print(d)
stopifnot(max(abs(d$z))<5)
