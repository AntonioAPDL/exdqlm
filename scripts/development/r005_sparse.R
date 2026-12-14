# Rscript scripts/development/r005_sparse.R EVIDENCE OUTPUT WORKERS
# Matched unique designs behind all 18 historical normalized RHS attempts.
library(exdqlm)
a <- commandArgs(TRUE)
out <- a[2]; dir.create(out,recursive=TRUE,showWarnings=FALSE)
old <- read.csv(file.path(a[1],"V05","archived.csv"))
old$original_row <- seq_len(nrow(old))
old <- subset(old,vb & prior=="rhs")
keys <- c("scenario","replicate","n","p","rho","al","hetero")
cells <- unique(old[keys])
stopifnot(nrow(old)==18,nrow(cells)==16)
jobs <- expand.grid(cell=seq_len(nrow(cells)),start=c(.05,.25,1))
one <- function(i) {
  row <- jobs[i,]
  with(cells[row$cell,],{
    set.seed(71700+100*scenario+replicate)
    L <- chol(rho^abs(outer(2:p,2:p,"-")))
    gen <- function(m) cbind(1,matrix(rnorm(m*(p-1)),m)%*%L)
    X <- gen(n); test <- gen(1000)
    b <- c(1,2,-1.5,rep(0,p-3))
    z <- seq(-1,1,length.out=n)
    y <- drop(X%*%b)+exp(hetero*.5*z)*rnorm(n)
    sm <- if(hetero) exal_scale("log",Z=cbind(z),nodes=96) else exal_scale(nodes=96)
    fit <- tryCatch(exalStaticLDVB(y,X,.5,al.ind=al,scale_model=sm,beta_prior="rhs",
      beta_prior_controls=list(tau0=.25,init_tau=row$start,rhs_vb="product_gaussian"),
      max_iter=1200L,tol=1e-5,verbose=FALSE,n.samp=4),error=identity)
    ans <- data.frame(row,ok=FALSE,iter=NA,tau=NA,rmse=NA,error="")
    if (inherits(fit,"error")) ans$error <- conditionMessage(fit) else {
      d <- fit$diagnostics; s <- fit$beta_prior$summary
      ans$ok <- fit$converged && !d$grid_warning && !s$collapse_flag &&
        !s$stalled && !d$scale_stalled && !length(d$spd_repairs) && all(is.finite(d$elbo))
      ans$iter <- fit$iter; ans$tau <- s$tau
      ans$rmse <- sqrt(mean((test%*%(fit$qbeta$m-b))^2))
      ans$error <- if(ans$ok) "" else paste("converged",fit$converged,"grid",d$grid_warning,
        "collapse",s$collapse_flag,"stalled",s$stalled,"repairs",length(d$spd_repairs))
    }
    write.csv(ans,file.path(out,sprintf("attempt%02d.csv",i)),row.names=FALSE)
    list(row=ans,signal=if(ans$ok) drop(X%*%fit$qbeta$m)/sd(y))
  })
}
runs <- parallel::mclapply(seq_len(nrow(jobs)),one,mc.cores=as.integer(a[3]),
                          mc.preschedule=FALSE,mc.set.seed=FALSE)
stopifnot(all(vapply(runs,is.list,logical(1))))
summary <- do.call(rbind,lapply(runs,"[[","row"))
write.csv(summary,file.path(out,"attempts.csv"),row.names=FALSE)
cells$gap <- vapply(seq_len(nrow(cells)),function(i){
  idx <- which(summary$cell==i)
  if(!all(summary$ok[idx])) return(NA_real_)
  max(apply(do.call(cbind,lapply(runs[idx],"[[","signal")),1,function(x)diff(range(x))))
},numeric(1))
cells$resolved <- is.finite(cells$gap) & cells$gap<=.01
write.csv(cells,file.path(out,"cells.csv"),row.names=FALSE)
write.csv(merge(old[c(keys,"original_row")],cells,by=keys),file.path(out,"historical.csv"),row.names=FALSE)
print(cells)
