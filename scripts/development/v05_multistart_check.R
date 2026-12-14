library(exdqlm)
path <- dirname(normalizePath(sub("^--file=","",grep("^--file=",commandArgs(),value=TRUE)[1])))
source(file.path(path,"v05_multistart.R"))
dest <- commandArgs(TRUE)[1]
dir.create(dest,recursive=TRUE,showWarnings=FALSE)
cases <- list()
for(j in c(1L,3L)) {
  p <- if(j==1) 10 else 36
  n <- if(j==1) 200 else 30
  rho <- if(j==1) 0 else .8
  set.seed(if(j==1) 71801 else 94523)
  X <- cbind(1,matrix(rnorm(n*(p-1)),n)%*%chol(rho^abs(outer(2:p,2:p,"-"))))
  invisible(rnorm(1000*(p-1)))
  y <- 1+2*X[,2]-1.5*X[,3]+rnorm(n)
  a <- list(y=y,X=X,p0=.5,al.ind=TRUE,scale_model=exal_scale(nodes=32),
            beta_prior_controls=list(tau0=.25),n.samp=4,max_iter=1000,verbose=FALSE)
  z <- v05_multistart(a,signal_tolerance=.01)
  cases[[as.character(j)]] <- data.frame(scenario=j,z$attempts,
      range=z$training_signal_range,resolved=z$resolved)
  stopifnot(z$resolved==(j==1),is.null(z$fit)==(j==3))
}
write.csv(do.call(rbind,cases),file.path(dest,"multistart.csv"),row.names=FALSE)
