# Compare dense reference to new grid and quantify aliasing.
library(exdqlm)
out <- commandArgs(TRUE)[1]
dir.create(out,showWarnings=FALSE,recursive=TRUE)
grid <- exdqlm:::.scale_grid
old <- function(n) {
  j <- 1:(n-1); M <- matrix(0,n,n); M[cbind(j,j+1)] <- j/sqrt(4*j*j-1)
  E <- eigen(M+t(M),symmetric=TRUE)
  cbind(E$values,2*E$vectors[1,]^2)
}
res <- do.call(rbind,lapply(c(128,129,192,384,768),function(k) {
   t1 <- system.time(x<-old(k))[3]
   t2 <- system.time(y<-grid(k,-1,1))[3]
   data.frame(nodes=k,dense=t1,new=t2,error=max(abs(x-y)))
}))
write.csv(res,file.path(out,"grid.csv"),row.names=FALSE)
stopifnot(max(res$error)<1e-12)
# Deliberately put a narrow peak between both grids. Pure ESS and
# successive agreement do not certify an arbitrary multimodal kernel.
peak <- .36
fn <- function(x) dnorm(x,0,.15)+dnorm(x,peak,.00025)
res <- do.call(rbind,lapply(c(24,48,96,192,384,768,4096,8192),function(k) {
  g <- grid(k,-1,1); w <- fn(g[,1])*g[,2]
  data.frame(nodes=k,mass=sum(w),mean=weighted.mean(g[,1],w),
             ess=sum(w)^2/sum(w^2),exact_mean=peak/(1+diff(pnorm(c(-1,1),0,.15))))
}))
write.csv(res,file.path(out,"alias.csv"),row.names=FALSE)
