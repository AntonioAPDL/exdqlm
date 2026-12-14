# Recompute paired Monte Carlo contrasts by independent history.
dest <- commandArgs(TRUE)[1]
path <- function(f) file.path(dest,paste0(f,".csv"))
z <- read.csv(gzfile(paste0(path("calendar_raw"),".gz")))
w <- subset(z,L==1,select=c(id,lead,scenario,cover_avg,cover_last,width))
d <- merge(z,w,by=c("id","lead","scenario"),suffixes=c("","_iid"))
stopifnot(nrow(d)==nrow(z))
delta <- function(a,b) {
  x <- a-b
  c(delta=mean(x),se=sd(x)/sqrt(length(x)))
}
mat <- do.call(rbind,lapply(split(d,interaction(d$lead,d$L,d$scenario)),function(s) {
  p <- delta(s$cover_avg,s$cover_avg_iid); q <- delta(s$cover_last,s$cover_last_iid)
  u <- delta(s$width,s$width_iid)
  data.frame(scenario=s$scenario[1],h=s$lead[1],L=s$L[1],histories=nrow(s),
   gain_avg=p[1],mcse_avg=p[2],gain_last=q[1],mcse_last=q[2],
   width_diff=u[1],se_width=u[2])
}))
write.csv(mat,path("block_contrasts"),row.names=FALSE)
a <- read.csv(path("issued"))
write.csv(aggregate(cbind(issued=rep(1,nrow(a)),usable=as.integer(ok))~method+delay+h,a,sum),
          path("retention"),row.names=FALSE)
x <- read.csv(path("series"))
m <- aggregate(cbind(loss,hit,excess,error_q,prob_abs)~method+delay+h,x,mean)
write.csv(m,path("series_mean"),row.names=FALSE)
# Compare procedures on the same independent histories, using average
# excess loss across origins and leads. Keep delay strata distinct.
v <- aggregate(excess~method+delay+id,x,mean)
v <- merge(v,subset(v,method=="AL",select=c(delay,id,excess)),by=c("delay","id"),
           suffixes=c("","_AL"))
k <- do.call(rbind,lapply(split(v,interaction(v$method,v$delay)),function(s) {
  out <- delta(s$excess,s$excess_AL)
  data.frame(delay=s$delay[1],method=s$method[1],worlds=nrow(s),
     excess=mean(s$excess),diff_vs_AL=out[1],mcse=out[2])
}))
write.csv(k,path("series_paired"),row.names=FALSE)
print(k)
