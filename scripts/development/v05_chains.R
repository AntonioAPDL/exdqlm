# Matched normalized regularized horseshoe posterior for the archived AL fixture.
library(exdqlm)
args <- commandArgs(TRUE); dest <- args[1]
keep <- if (length(args)>=2L) as.integer(args[2]) else 8000L
stopifnot(keep >= 1000L)
dir.create(dest,recursive=TRUE,showWarnings=FALSE)
save_table <- function(x,f) write.csv(x,file.path(dest,paste0(f,".csv")),row.names=FALSE)
# Split and rank-normalise before calculating scale reduction and ESS.
# Within-chain autocovariances use divisor N. Geyer's initial positive
# monotone sequence truncates complete pairs and omits the final odd lag.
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
set.seed(71801)
X <- cbind(1,matrix(rnorm(1800),200))
T0 <- cbind(1,matrix(rnorm(9000),1000))
truth <- c(1,2,-1.5,rep(0,7))
y <- drop(X%*%truth)+rnorm(200)
chains <- list()
for(i in seq_len(4L)) {
  set.seed(58000+i)
  ctrl <- list(tau0=.25,init_tau=c(.02,.1,1,4)[i])
  f <- exalStaticMCMC(y,X,.5,al.ind=TRUE,scale_model=exal_scale(nodes=32),
      beta_prior="rhs",beta_prior_controls=ctrl,verbose=FALSE,n.mcmc=keep,n.burn=2000,
      init=list(beta=rep(c(-.2,.3,.1,0)[i],10),sigma=c(.1,1,.4,2)[i]))
  b <- as.matrix(f$samp.beta)
  colnames(b) <- paste0("beta",seq_len(ncol(b)))
  chains[[i]] <- cbind(b,scale=as.numeric(f$samp.sigma),tau=f$samp.tau,slab=f$samp.c2,
    log_tau=log(f$samp.tau),product2=f$samp.tau*f$samp.lambda[,2],
    product3=f$samp.tau*f$samp.lambda[,3],product4=f$samp.tau*f$samp.lambda[,4])
  message("Finished chain ",i)
}
tab <- do.call(rbind,lapply(colnames(chains[[1]]),function(nm) {
  mat <- sapply(chains,function(z) z[,nm])
  q <- data.frame(variable=nm,diagnose(mat),q025=quantile(mat,.025),median=median(mat),q975=quantile(mat,.975))
  q$pass <- with(q,rank_rhat<1.01 & bulk_ess>1000 & tail_ess>400 & mean_mcse<.02*sd)
  q
}))
save_table(tab,"matched_mcmc")
print(tab)
print(sqrt(mean((T0%*%(tab$mean[1:10]-truth))^2)))
