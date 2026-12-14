# Verify the cap effect independently from posterior-specific derivatives.
# Run after v05_panel.R. The trace indexes local scales by active slope,
# so lambda1 corresponds to beta2 with the intercept excluded.
out <- commandArgs(TRUE)[1]
d <- read.csv(file.path(out,"results.csv"))
trace_at <- function(i) read.csv(file.path(out,sprintf("trace%02d.csv",i)))
last <- function(i) tail(trace_at(i),1)
check <- function(i) {
  p <- d$p[i]
  r <- last(i)
  lambda <- as.numeric(r[paste0("lambda",1:(p-1))])
  m <- as.numeric(r[paste0("beta",2:p)])
  v <- as.numeric(r[paste0("beta_var",2:p)])
  B <- m*m+v
  # The auxiliary log target averaged over q(beta), with all normalizers.
  target <- function(x) {
    l <- exp(x[1:(p-1)]); tau <- exp(x[p]); u <- exp(x[p+1])
    prec <- (l*tau)^(-2)+1/u
    sum(dnorm(sqrt(B),sd=1/sqrt(prec),log=TRUE))+
      sum(dcauchy(l,log=TRUE))+dcauchy(tau,scale=.25,log=TRUE)+
      dgamma(1/u,2,rate=2,log=TRUE)+sum(x[1:p])-x[p+1]
  }
  x <- log(c(lambda,r$tau,r$slab))
  h <- 1e-5
  g <- vapply(seq_along(x),function(k) {
    a <- replace(x,k,x[k]+h); b <- replace(x,k,x[k]-h)
    (target(a)-target(b))/(2*h)
  },numeric(1))
  data.frame(id=i,cap=d$cap[i],tau=r$tau,global_log=log(r$tau),
    local1_log=log(lambda[1]),product1=lambda[1]*r$tau,
    precision1=r$prior_precision1,median_precision=median(as.numeric(r[paste0("prior_precision",1:(p-1))])),
    gradient1=g[1],gradient_global=g[p],gradient_slab=g[p+1],
    score_discrepancy=abs(max(abs(g))-r$mode_gradient),
    proxy=r$objective,kappa_qbeta=r$kappa_qbeta)
}
rows <- which(d$prior=="laplace_delta")
cap <- do.call(rbind,lapply(rows,check))
write.csv(cap,file.path(out,"boundary_oracle.csv"),row.names=FALSE)
stopifnot(max(cap$score_discrepancy)<1e-6,all(d$collapse[rows]),!any(d$stopped[rows]))
tr <- subset(cap,id %in% c(16,22,23))
stopifnot(diff(range(tr$global_log+tr$cap))<1e-4,all(tr$gradient1>0))
print(tr)
# Disagreement is a finding even if every optimizer returned a finite solution.
sel <- which(d$prior=="gaussian")
a <- cbind(d[sel,],final_objective=vapply(sel,function(i) last(i)$objective,numeric(1)))
a$best_objective <- unlist(ave(a$final_objective,a$scenario,FUN=max))==a$final_objective
write.csv(a,file.path(out,"start_sensitivity.csv"),row.names=FALSE)
print(a[c("scenario","start","iter","tau","signal2","final_objective","test_rmse")])
