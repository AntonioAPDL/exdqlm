# Rscript v08_regression.R output design [M] [B] [first id]
# The AL posterior factorizes in the binary one-hot design. For each group
# integrate the weighted likelihood exactly, counting one N(0,4) prior.
suppressPackageStartupMessages(library(exdqlm))
a <- commandArgs(TRUE); root <- a[1]
scenario <- match.arg(a[2],c("median_AL","tail_t5","intermediate_normal"))
M <- if(length(a)>2) as.integer(a[3]) else 1000L
B <- if(length(a)>3) as.integer(a[4]) else 999L
first <- if(length(a)>4)as.integer(a[5]) else 1L
out <- file.path(root,if(first==1L)scenario else paste0(scenario,"_extension"));dir.create(out,recursive=TRUE,showWarnings=FALSE)
here <- dirname(normalizePath(sub("^--file=","",grep("^--file=",commandArgs(),value=TRUE)[1])))
Rcpp::sourceCpp(file.path(here,"v08_exact.cpp"))
RNGkind("Mersenne-Twister","Inversion","Rejection")
tau <- switch(scenario,median_AL=.5,tail_t5=.05,intermediate_normal=.25)
offset <- switch(scenario,median_AL=910000L,tail_t5=920000L,intermediate_normal=930000L)
levels <- c(.8,.9,.95)
n <- if(tau==.05) 47L else 21L
truth <- c(-.5,1); scale <- c(.6,1.4)
s <- scale*switch(scenario,median_AL=.5,tail_t5=dt(qt(.05,5),5)*1.25,intermediate_normal=dnorm(qnorm(.25)))
idx <- list(seq_len(n),n+seq_len(n)); X <- diag(2)[rep(1:2,each=n),]
# Closed-form posterior quantiles on unweighted samples. Each log density
# is linear plus a common quadratic term between consecutive responses.
posterior <- function(y,s) {
  cut <- c(-Inf,y,Inf)
  h <- (tau*n-0:n)/s
  m <- 4*h; l <- (head(cut,-1)-m)/2; u <- (tail(cut,-1)-m)/2
  right <- l>0
  A <- pnorm(ifelse(right,-u,l),log.p=TRUE)
  H <- pnorm(ifelse(right,-l,u),log.p=TRUE)
  lp <- H+log(-expm1(A-H))
  logmass <- c(0,cumsum(y))/s+2*h*h+lp
  weight <- exp(logmass-max(logmass)); w <- weight/sum(weight)
  function(probs) {
    k <- findInterval(probs,cumsum(w))+1L
    f <- (probs-c(0,cumsum(w))[k])/w[k]
    f <- ifelse(right[k],1-f,f)
    a <- log1p(-f)+A[k];b <- log(f)+H[k];mx <- pmax(a,b)
    m[k]+ifelse(right[k],-2,2)*qnorm(mx+log(exp(a-mx)+exp(b-mx)),log.p=TRUE)
  }
}
one <- function(i,verify=FALSE) {
  set.seed(offset+i)
  noise <- switch(scenario,median_AL=rexp(2*n)-rexp(2*n),
    tail_t5=rt(2*n,5)-qt(tau,5),intermediate_normal=rnorm(2*n)-qnorm(tau))
  y <- as.vector(sapply(1:2,function(g)sort(truth[g]+scale[g]*noise[idx[[g]]])))
  W <- matrix(rexp(2*n*B),nrow=2*n)
  W <- cbind(1,2*n*sweep(W,2,colSums(W),"/"))
  fixed <- W
  for(j in idx) fixed[j,] <- n*sweep(W[j,],2,colSums(W[j,]),"/")
  f <- lapply(1:2,function(g)v08_fit(y[idx[[g]]],cbind(W[idx[[g]],],fixed[idx[[g]],-1]),tau,s[g]))
  pt <- function(x) vapply(f,function(j)unname(j[1,x]),numeric(1))
  if(verify) return(list(W=W,fixed=fixed,y=y,f=f,s=s,tau=tau,X=X))
  # Six probabilities for three interval levels. All bootstrap summaries
  # use type 7 quantiles and the first column is the unit-mass fit.
  prob <- c((1-levels)/2,(1+levels)/2)
  rawvb <- outer(qnorm(prob),sqrt(pt("V"))) + matrix(pt("vb"),6,2,byrow=TRUE)
  exact <- sapply(1:2,function(g)posterior(y[idx[[g]]],s[g])(prob))
  format <- function(lim,method,estimand,truth=truth0,sim=FALSE) {
    lo <- lim[1:3,];hi <- lim[4:6,]
    t <- rep(truth,each=3)
    lower <- as.vector(lo);upper <- as.vector(hi)
    inc <- lower<=t & t<=upper
    score <- upper-lower+2/(1-levels)*(pmax(lower-t,0)+pmax(t-upper,0))
    data.frame(id=i,method=method,target=estimand,level=levels,group=rep(c("low","high"),each=3),
      simultaneous=sim,lower,upper,truth=t,covered=inc,width=upper-lower,score,
      joint=rep(inc[1:3]&inc[4:6],2))
  }
  truth0 <- truth
  groups <- list(format(rawvb,"LDVB","coefficient"),format(exact,"exact_AL","coefficient"))
  ess <- list(); k <- 1L
  for(type in c("pairs","stratified")) {
    j <- 1L+seq_len(B)+if(type=="pairs")0 else B
    ess[[k]] <- c(mean(f[[1]][j,"ess"]),mean(f[[2]][j,"ess"]));k <- k+1L
    for(base in c("vb","post","emp","shift")) {
      draws <- vapply(f,function(z)if(base=="shift") z[j,"emp"]-z[j,"vb"] else z[j,base],numeric(B))
      lim <- apply(draws,2,quantile,prob,names=FALSE)
      m <- paste(base,type,sep="_")
      if(base=="shift") {
        # No assumed finite-sample population target for a regularized
        # correction. Only record its estimated uncertainty, separately.
        groups[[length(groups)+1L]] <- format(lim,m,"calibration_coefficient",c(NA_real_,NA_real_))
        next
      }
      groups[[length(groups)+1L]] <- format(lim,m,"coefficient")
      if(base=="vb") {
        sd0 <- apply(draws,2,sd)
        ratio <- abs(sweep(sweep(draws,2,pt(base),"-"),2,sd0,"/"))
        q <- quantile(pmax(ratio[,1],ratio[,2]),levels,names=FALSE)
        band <- matrix(pt(base),6,2,byrow=TRUE)+outer(c(-q,q),sd0)
        groups[[length(groups)+1L]] <- format(band,m,"coefficient",sim=TRUE)
      }
    }
  }
  list(raw=do.call(rbind,groups),
     stats=data.frame(id=i,seed=offset+i,group=1:2,ess_pairs=ess[[1]],ess_stratified=ess[[2]],
        maxit=vapply(f,function(z)max(z[,"sweeps"]),numeric(1)),vb=pt("vb"),exact=pt("post"),emp=pt("emp")))
}
saveRDS(one(first,TRUE),file.path(out,"fixture.rds"))
raw <- stats <- vector("list",M);start <- proc.time()[3]
for(i in seq_len(M)) {
  z <- one(i+first-1L); raw[[i]] <- z$raw;stats[[i]] <- z$stats
  if(i%%100==0)message(i," completed in ",round(proc.time()[3]-start,2)," seconds")
}
d <- do.call(rbind,raw)
write.csv(do.call(rbind,stats),file.path(out,"fits.csv"),row.names=FALSE)
con <- gzfile(file.path(out,"intervals.csv.gz"),"w")
write.csv(d,con,row.names=FALSE)
close(con)
agg <- do.call(rbind,lapply(split(d,interaction(d$method,d$group,d$level,d$simultaneous,drop=TRUE)),function(g){
  stopifnot(nrow(g)==M)
  ninc <- sum(g$covered)
  ci <- if(!is.na(ninc))binom.test(ninc,M)$conf.int else c(NA,NA)
  cbind(g[1,c("method","group","target","level","simultaneous")],
    data.frame(M,B,covered=ninc,estimate=mean(g$covered),mcse=sd(g$covered)/sqrt(M),lo=ci[1],hi=ci[2],
      width=mean(g$width),score=mean(g$score),joint=mean(g$joint),joint_mcse=sd(g$joint)/sqrt(M)))
}))
write.csv(agg,file.path(out,"summary.csv"),row.names=FALSE)
