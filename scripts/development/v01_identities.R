# Run against an installed development package, with a destination CSV path.
library(exdqlm)
args <- commandArgs(TRUE)
stopifnot(length(args)==1L,!file.exists(args[1]))
x <- seq(-1,1,length.out=23)
X <- cbind(1,x)
y <- .8+1.3*x+sin(4*x)
p <- .35
b <- c(.1,-.2)
V <- matrix(c(2,.05,.05,1),2)
static <- function(ind=TRUE,g=NULL,scale=exal_scale(),w=NULL) {
  exalStaticLDVB(y,X,p,b0=b,V0=V,a_sigma=2.1,b_sigma=1.1,al.ind=ind,
    fixed_sigma=.55,fixed_gamma=g,scale_model=scale,case_weights=w,
    tol=1e-10,max_iter=1000,n.samp=4,verbose=FALSE)
}
set.seed(172911)
base <- static()
chk <- function(other) {
  stopifnot(isTRUE(base$converged),isTRUE(other$converged))
  max(abs(base$qbeta$m-other$qbeta$m),abs(base$qbeta$V-other$qbeta$V))
}
z <- c(unit_mass=chk(static(w=rep(1,length(y)))),
       fixed_zero=chk(static(FALSE,0)),
       unit_scale=chk(static(scale=exal_scale("known",offset=rep(1,length(y))))))
# Same time-zero law, identity transitions, no noise, fixed sigma and shape.
m <- as.exdqlm(list(GG=array(diag(2),c(2,2,1)),FF=t(X),m0=b,C0=V))
fit <- exdqlmLDVB(y,p,m,df=1,dim.df=2,dqlm.ind=TRUE,fix.sigma=TRUE,
    sig.init=.55,exps0=drop(X%*%b),evolution=matrix(0,2,2),
    vb_control=list(max_iter=1000),tol=1e-10,n.samp=4,verbose=FALSE)
stopifnot(isTRUE(fit$converged))
q <- fit$theta.out
stopifnot(identical(dim(q$sm),c(2L,length(y))),identical(dim(q$sC),c(2L,2L,length(y))))
z["zero_evolution"] <- max(abs(q$sm-as.vector(base$qbeta$m)),
                            abs(q$sC-as.vector(base$qbeta$V)))
print(z)
write.csv(data.frame(check=names(z),max_abs_error=unname(z)),args[1],row.names=FALSE)
stopifnot(max(z)<1e-5)
