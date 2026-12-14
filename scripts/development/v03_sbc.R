# Rscript v03_sbc.R OUTPUT [AL|exAL] [pilot count] [confirm count]
suppressPackageStartupMessages(library(exdqlm))
a <- commandArgs(TRUE)
stopifnot(length(a)>=2)
out <- a[1]; fam <- match.arg(a[2], c("AL","exAL"))
N <- if(length(a)>2) as.integer(a[3:4]) else c(100L,1000L)
dir.create(out,recursive=TRUE,showWarnings=FALSE)
options(exdqlm.scale_backend="cpp")
RNGkind("Mersenne-Twister","Inversion","Rejection")
# Exact CDF of b | y, fixed AL scale and N(0,4), via intervals where
# check loss is affine in b. Integration independently splits at knots.
pit <- function(y,tau,s,b) {
  y <- sort(y); n <- length(y); sumY <- c(0,cumsum(y))
  logf <- function(u) {
    k <- findInterval(u,y)
    -u^2/8-(tau*sumY[n+1]-sumY[k+1]+(k-n*tau)*u)/s
  }
  peak <- max(logf(c(0,y)))
  intervals <- sort(c(-Inf,y,b,Inf))
  masses <- mapply(function(l,r)
    integrate(function(z) exp(logf(z)-peak),l,r,rel.tol=1e-10,abs.tol=1e-13)$value,
    head(intervals,-1),tail(intervals,-1))
  sum(masses[tail(intervals,-1)<=b])/sum(masses)
}
# Fixed shape 0.35, known relative scale with independent IG(3,1)
# baseline scale. Half-normal convolution generator never calls the package.
one <- function(i,stage) {
  seed <- 8930000L+stage*10000L+as.integer(fam=="exAL")*100000L+i
  set.seed(seed)
  n <- 12L
  b <- rnorm(1,0,2); tau <- .35; al <- fam=="AL"
  g <- if(al) 0 else .35
  s <- if(al) .5 else 1/rgamma(1,shape=3,rate=1)
  r <- if(al) rep(1,n) else exp(seq(-.4,.4,length.out=n))
  p <- tau/(2*pnorm(-g)*exp(g^2/2))
  y <- b+s*r*(rexp(n,p)-rexp(n,1-p)+g*abs(rnorm(n))/(1-p))
  f <- exalStaticMCMC(y,matrix(1,n),tau,V0=matrix(4),a_sigma=3,b_sigma=1,
      al.ind=al,fixed_gamma=if(!al)g,fixed_sigma=if(al)s,
      scale_model=if(al)exal_scale() else exal_scale("known",offset=r),
      n.mcmc=19,n.burn=130,thin=16,verbose=FALSE)
  value <- function(x,param,truth,pit=NA_real_) {
    d <- as.numeric(x)
    z <- (d-mean(d))/sd(d)
    data.frame(family=fam,stage=c("pilot","confirm")[stage],seed=seed,id=i,
      parameter=param,truth=truth,rank=sum(d<truth),exact_pit=pit,
      lag1=sum(head(z,-1)*tail(z,-1))/18,
      even_rank=sum(d[seq(2,18,2)]<truth),post_mean=mean(d),post_sd=sd(d))
  }
  z <- value(f$samp.beta,"beta",b,if(al)pit(y,tau,s,b) else NA_real_)
  if(!al) z <- rbind(z,value(f$samp.sigma,"sigma",s))
  z
}
tab <- list()
for(stage in 1:2) {
  rows <- vector("list",N[stage])
  for(i in seq_along(rows)) {
    rows[[i]] <- one(i,stage)
    if(i%%100==0L || i==N[stage]) {
      d <- do.call(rbind,rows)
      write.csv(d,file.path(out,paste0(fam,"_",stage,".csv")),row.names=FALSE)
      message("Completed ",fam," stage ",stage," i=",i)
    }
  }
  for(q in unique(d$parameter)) {
    r <- subset(d,parameter==q)
    for(method in c("thin16","thin32",if(fam=="AL")"exact_pit")) {
      k <- switch(method,thin16=r$rank%/%2L,thin32=r$even_rank,exact_pit=pmin(9,floor(r$exact_pit*10)))
      nr <- nrow(r); count <- as.integer(table(factor(k,levels=0:9)))
      ci <- t(vapply(count,function(x) binom.test(x,nr,conf.level=1-.05/10)$conf.int,numeric(2)))
      tab[[length(tab)+1L]] <- data.frame(family=fam,stage=r$stage[1],parameter=q,method=method,
        bin=0:9,count=count,n=nr,frequency=count/nr,lower=ci[,1],upper=ci[,2],
        mean_rank_bin=mean(k),mcse_rank_bin=sd(k)/sqrt(nr),
        empirical_lag1=if(method=="thin16")mean(r$lag1) else NA_real_,
        max_error=max(abs(count/nr-.1)))
    }
  }
  write.csv(do.call(rbind,tab),file.path(out,paste0(fam,"_bins.csv")),row.names=FALSE)
}
