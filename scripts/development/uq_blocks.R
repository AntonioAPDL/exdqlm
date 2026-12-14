# Usage: Rscript uq_blocks.R output-dir histories replicates
# Known Gaussian AR(1), fixed issued forecasts, no parameter estimation.
library(exdqlm)
args <- commandArgs(trailingOnly = TRUE)
out <- if (length(args)) args[1] else "uq-blocks"
M <- if (length(args) > 1L) as.integer(args[2]) else 5L
B <- if (length(args) > 2L) as.integer(args[3]) else 19L
stopifnot(M>1, B>1)
dir.create(out, recursive=TRUE, showWarnings=FALSE)
phi <- .7
tau <- .3
h <- 5L
n <- 180L
bias <- .4
level <- .95
sd_h <- sqrt(sum(phi^(2*(0:(h-1)))))
one_path <- function(i) {
  set.seed(74000L+i)
  y <- numeric(n+h)
  y[1] <- rnorm(1,sd=1/sqrt(1-phi^2))
  for(t in 2:(n+h)) y[t] <- phi*y[t-1]+rnorm(1)
  j <- seq_len(n)
  records <- data.frame(origin=j,training_end=j,horizon=h,level=tau,target_time=j+h,
                        available_time=j+h,spread=sd_h,y=y[j+h],
                        raw_q=phi^h*y[j]+qnorm(tau)*sd_h+bias)
  a <- exal_calibrate(records,method="global",as_of=n+h)
  # The population residual tau-quantile equals minus the imposed bias.
  # Width one is an intentionally independent benchmark.
  do.call(rbind,lapply(c(1L,5L,10L,20L),function(L) {
    z <- exal_uncertainty(a,B=B,level=level,seed=84000L+i,block_length=L)
    ci <- z$summary[1,]
    data.frame(history=i,block=L,error=ci$point+bias,
               cover=ci$lower<=-bias & -bias<=ci$upper,width=ci$upper-ci$lower,
               median_block_ess=median(z$block_ess))
  }))
}
d <- do.call(rbind,lapply(seq_len(M),one_path))
g <- aggregate(cbind(error,cover,width,median_block_ess)~block,d,mean)
g$coverage_mcse <- sqrt(g$cover*(1-g$cover)/M)
write.csv(d,file.path(out,"blocks.csv"),row.names=FALSE)
write.csv(g,file.path(out,"block_summary.csv"),row.names=FALSE)
print(g)
