# Usage: Rscript desn_replay.R frozen.csv.gz output.csv
library(exdqlm)
args <- commandArgs(TRUE)
x <- read.csv(args[1])
stopifnot(nrow(x)==50000L,identical(sort(unique(x$rep)),0:49))
out <- lapply(split(x,x$rep),function(d) {
  stopifnot(nrow(d)==1000L)
  records <- function(i,y,q,g) data.frame(origin=i,training_end=i,horizon=1,
     target_time=i+1,available_time=i+1,level=.9,raw_q=q,spread=1,regime=g,y=y)
  # Calibration archive supplies residuals. Represent the same residuals
  # with zero actions and do not claim to reconstruct training predictions.
  cal <- records(2500:3499,d$e,0,d$hc)
  test <- records(3500:4499,d$y,d$raw,d$h)
  a <- exal_calibrate(cal,"global",as_of=3500)
  b <- exal_calibrate(cal,"global",as_of=3500,regime_mass=50)
  f <- exal_score(a,test,4500)
  g <- exal_score(b,test,4500)
  data.frame(rep=d$rep[1],n=nrow(d),global_error=max(abs(f$corrected-d$glob)),
    regime_error=max(abs(g$corrected-d$two)),raw=mean(g$raw_loss),
    global=mean(f$corrected_loss),regime=mean(g$corrected_loss),
    global_hit=mean(f$corrected_hit),regime_hit=mean(g$corrected_hit))
})
z <- do.call(rbind,out)
write.csv(z,args[2],row.names=FALSE)
print(colMeans(z))
print(max(z$global_error,z$regime_error))
stopifnot(max(z$global_error,z$regime_error)<1e-11)
