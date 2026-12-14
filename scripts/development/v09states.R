# Usage: Rscript scripts/development/v09states.R OUTPUT
library(exdqlm)
dest <- commandArgs(TRUE)[1]
dir.create(dest,showWarnings=FALSE,recursive=TRUE)
getpkg <- function(name) getFromNamespace(name,"exdqlm")
set.seed(90901)
# Seasonal state plus a transfer input, with 18 consecutive missing times.
n <- 42L; p <- 5L; t <- seq_len(n)
X <- matrix(.4*cos(.31*t)+.2*sin(.73*t))
base <- polytrendMod(1,.3,.8)+seasMod(12,1,C0=diag(2))
initial <- getpkg(".prepare_transfer_inputs")(1:n,X,base,1,3,.84,1,c(.5,-.3),diag(2))$tf.model
stopifnot(all(initial$GG[4,5,]==X[,1]),all(initial$GG[4,4,]==.84))
observed <- !(t %in% c(1,11:28,39))
F <- initial$FF; G <- initial$GG; v <- exp(.5*sin(.29*t))
# Explicit independent Gaussian coordinates for the whole model.
# At most one nonzero state shock per time, sometimes none.
innov <- rbind(.15*cos(t/5),.06,.02,sin(t/7)*.12,.022)
innov[,17:22] <- 0
Q <- array(0,c(p,p,n))
loadings <- matrix(0,n*p,n+p)
m <- numeric(n*p)
ix <- function(i) (i-1)*p+seq_len(p)
last <- initial$m0
A <- cbind(t(chol(initial$C0)),matrix(0,p,n))
H <- matrix(0,n,n*p)
for(i in t) {
  Q[,,i] <- tcrossprod(innov[,i])
  A <- G[,,i]%*%A
  A[,p+i] <- innov[,i]
  last <- drop(G[,,i]%*%last)
  m[ix(i)] <- last
  loadings[ix(i),] <- A
  H[i,ix(i)] <- F[,i]
}
state <- drop(m+loadings%*%rnorm(n+p))
y <- drop(H%*%state)+sqrt(v)*rnorm(n)
V <- tcrossprod(loadings)
D <- H%*%V%*%t(H)+diag(v)
U <- V%*%t(H); r <- drop(y-H%*%m)
obs <- which(observed)
condition <- function(idx,o) {
  if(!length(o)) return(list(m=m[idx],C=V[idx,idx,drop=FALSE]))
  B <- U[idx,o,drop=FALSE]%*%solve(D[o,o,drop=FALSE])
  list(m=m[idx]+drop(B%*%r[o]),C=V[idx,idx]-B%*%t(U[idx,o,drop=FALSE]))
}
post <- condition(seq_len(n*p),obs)
fm <- matrix(0,p,n); fC <- sC <- lag <- 0*Q
for(i in t) {
  f <- condition(ix(i),obs[obs<=i])
  fm[,i] <- f$m
  fC[,,i] <- f$C
  sC[,,i] <- post$C[ix(i),ix(i)]
  if(i<n) lag[,,i] <- post$C[ix(i),ix(i+1L)]
}
logZ <- -length(obs)/2*log(2*pi)-sum(log(diag(chol(D[obs,obs]))))-
        sum(r[obs]*solve(D[obs,obs],r[obs]))/2
ref <- list(fm=fm,fC=fC,sm=matrix(post$m,p),sC=sC,lag=lag,logZ=logZ)
dyn <- list(model=initial,F=F,G=G,Q=Q,obs=observed)
a <- lapply(c("R","cpp"),function(engine) {
  options(exdqlm.scale_backend=engine)
  b <- getpkg(".scale_state")(dyn,y[obs],v[obs],FALSE)
  err <- vapply(names(ref),function(k) max(abs(ref[[k]]-b[[k]])),numeric(1))
  data.frame(engine,stat=names(err),max_error=err,row.names=NULL)
})
ans <- do.call(rbind,a)
write.csv(ans,file.path(dest,"dense.csv"),row.names=FALSE)
print(ans);stopifnot(max(ans$max_error)<1e-9)
options(exdqlm.scale_backend="cpp")
theta <- getpkg(".scale_state")(dyn,y[obs],v[obs],FALSE)
# FFBS is affine in the normal vector. Feed all basis vectors through
# the native trajectory routine, recovering the entire joint covariance
# deterministically in addition to the independent path simulation below.
draw <- getpkg("cpp_scale_path")
ffbs_map <- vapply(seq_len(n*p),function(k) {
  eps <- matrix(0,p,n)
  eps[k] <- 1
  as.vector(draw(theta$sm,theta$J,theta$root,eps)-theta$sm)
},numeric(n*p))
ffbs_gap <- max(abs(tcrossprod(ffbs_map)-post$C))
stopifnot(ffbs_gap<1e-9)
path <- getpkg(".scale_path")
M <- 16000
set.seed(90902)
Z <- replicate(M,as.vector(path(theta)))
err_m <- abs(rowMeans(Z)-post$m)/sqrt(diag(post$C)/M)
err_c <- abs(cov(t(Z))-post$C)/sqrt((post$C^2+outer(diag(post$C),diag(post$C)))/(M-1))
z <- data.frame(draws=M,coordinates=length(post$m),ffbs_gap=ffbs_gap,
    max_mean_z=max(err_m),max_cov_z=max(err_c),
    posterior_rmse=sqrt(mean((post$m-state)^2)),filter_rmse=sqrt(mean((as.vector(fm)-state)^2)))
write.csv(z,file.path(dest,"ffbs.csv"),row.names=FALSE)
print(z)
stopifnot(max(err_m,err_c)<6)
# Gaussian AR(1) with known terminal state. The package evolves the
# state, then independent Gaussian observation noise is added explicitly.
# The AL observations returned by predict() are not Gaussian.
set.seed(90903)
h <- 1:20
M <- 16000L
mod <- polytrendMod(1,1.3,0)
obj <- exdqlmLDVB(c(.2,.1,.4),.3,mod,1,evolution=matrix(0),fix.sigma=TRUE,
   sig.init=.4,dqlm.ind=TRUE,verbose=FALSE,n.samp=6)
ar_check <- function(phi) {
  W <- exp(.3*sin(2*pi*h/12)); R <- .4*exp(.25*cos(2*pi*h/12))
  fc <- predict(obj,3,max(h),matrix(1),matrix(phi),future_evolution=array(W,c(1,1,length(h))),
      return.draws=TRUE,joint_path=TRUE,n.samp=M,seed=90904)
  m <- 1.3*phi^h
  q <- vapply(h,function(j) sum(W[seq_len(j)]*phi^(2*(j-seq_len(j)))),numeric(1))
  stopifnot(max(abs(fc$ff-m),abs(fc$fQ-q))<1e-11)
  V <- q+R
  Y <- fc$signal_draws + sqrt(R)*matrix(rnorm(length(h)*M),nrow=length(h))
  cov_ref <- outer(h,h,function(i,j)q[pmin(i,j)]*phi^abs(i-j))+diag(R)
  err_cov <- abs(cov(t(Y))-cov_ref)/sqrt((cov_ref^2+outer(V,V))/(M-1))
  stopifnot(max(err_cov)<6)
  do.call(rbind,lapply(c(.05,.3,.5,.95),function(tau) {
    target <- m+qnorm(tau)*sqrt(V)
    sample_q <- apply(Y,1,quantile,probs=tau,type=1)
    mcse <- sqrt(V*tau*(1-tau)/M)/dnorm(qnorm(tau))
    data.frame(phi,h,tau,m,V,m_sample=rowMeans(Y),V_sample=apply(Y,1,var),target,sample_q,
       z_q=(sample_q-target)/mcse,z_m=(rowMeans(Y)-m)/sqrt(V/M),
       z_V=(apply(Y,1,var)-V)/(V*sqrt(2/(M-1))),max_cov_z=max(err_cov))
  }))
}
a <- do.call(rbind,lapply(c(.7,-.4),ar_check))
write.csv(a,file.path(dest,"AR_observed.csv"),row.names=FALSE)
print(apply(abs(a[c("z_q","z_m","z_V","max_cov_z")]),2,max))
stopifnot(max(abs(a$z_q),abs(a$z_m),abs(a$z_V))<6)
