library(exdqlm)
args <- commandArgs(TRUE)
print(packageVersion("exdqlm"))
set.seed(123)
x <- seq(-1,1,length.out=26)
X <- cbind(1,x)
y <- x+rnorm(26)
a <- exalStaticLDVB(y,X,.3,dqlm.ind=TRUE,n.samp=15,max_iter=50,verbose=FALSE)
b <- exalStaticMCMC(y,X,.3,n.burn=12,n.mcmc=15,verbose=FALSE)
d <- exdqlmLDVB(y,.3,polytrendMod(1,0,1),.9,1,dqlm.ind=TRUE,
                vb_control=list(max_iter=15),n.samp=15,verbose=FALSE)
p <- exdqlmForecast(26,3,d,matrix(1),matrix(1),return.draws=TRUE)
v <- list(a$samp.beta,b$samp.beta,b$samp.gamma,b$samp.sigma,d$samp.theta,p$ff,p$fQ,p$samp.fore,.Random.seed)
if(args[1]=="write") saveRDS(v,args[2]) else {
  z <- readRDS(args[2])
  print(mapply(identical,v,z))
  if (args[1] == "r006") {
    # R006 changes the GIG stream. Later RNG positions cannot be compared
    # across kernels. Keep exact checks upstream and on analytic forecasts.
    stopifnot(identical(lapply(v,dim),lapply(z,dim)),
              identical(lengths(v),lengths(z)),
              all(vapply(v,function(a) all(is.finite(a)),logical(1))),
              all(v[[4]]>0),identical(v[c(1,6,7)],z[c(1,6,7)]))
  } else stopifnot(identical(v,z))
}
