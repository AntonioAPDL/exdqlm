# Postprocess uq_coverage.R results by averaging locations within each data
# set, then comparing estimators across independent simulated data sets.
args <- commandArgs(trailingOnly=TRUE)
out <- if(length(args)) args[1] else "uq-study"
d <- read.csv(file.path(out,"raw.csv"),stringsAsFactors=FALSE)
d <- d[d$kind=="percentile",]
stopifnot(!anyDuplicated(d[c("dataset","method","x")]))
tau <- .3
scale <- 1+.5*d$x
z0 <- qnorm(tau)
z <- z0+d$error/scale
# Integrate the check loss analytically over the Gaussian test law.
d$excess <- scale * (dnorm(z)-dnorm(z0)+z*(pnorm(z)-tau))
d$mse <- d$error^2
if (!all(table(d$dataset,d$method)==3)) stop("Unbalanced evaluations")
g <- aggregate(cbind(cover,width,excess,mse)~dataset+method,d,mean)
a <- aggregate(cbind(cover,width,excess,mse)~method,g,mean)
a <- a[order(a$excess),]
print(a)
write.csv(a,file.path(out,"point_and_interval_means.csv"),row.names=FALSE)
z <- reshape(g[c("dataset","method","excess")],idvar="dataset",timevar="method",direction="wide")
z <- z[setdiff(names(z),"dataset")]
names(z) <- sub("^excess[.]","",names(z))
stopifnot(!anyNA(z),all(c("AL raw","exAL raw","QR") %in% names(z)))
b <- do.call(rbind,lapply(c("AL raw","exAL raw","QR"),function(baseline) {
  dif <- sweep(as.matrix(z),1,z[[baseline]],"-")
  data.frame(method=colnames(dif),baseline=baseline,difference=colMeans(dif),
             paired_mcse=apply(dif,2,sd)/sqrt(nrow(dif)))
}))
print(b)
write.csv(b,file.path(out,"paired_excess.csv"),row.names=FALSE)
