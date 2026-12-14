# Rscript scales.R refined/results.csv flat/results.csv output-directory
# Pair the same standardized innovations, including every test draw.
args <- commandArgs(TRUE)
d <- read.csv(args[1])
f <- read.csv(args[2])
dir.create(args[3],showWarnings=FALSE,recursive=TRUE)
key <- c("law","p","rep","method")
both <- merge(f,d,by=key,suffixes=c("_flat","_vary"))
stopifnot(nrow(both)==nrow(f),!anyDuplicated(both[key]),
          all(table(both$rep,both$law,both$p,both$method)==1),
          !any(both$flagged_flat),!any(both$flagged_vary))
# Preserve labels from the varying-scale panel as pairing keys.
# In the constant-scale panel, every law uses a multiplier of one.
cmp <- function(a,b) {
  k <- key[-4]
  z <- merge(both[both$method==a,],both[both$method==b,],by=k)
  stopifnot(nrow(z)==nrow(both)/length(unique(both$method)))
  u <- z$excess_flat.x-z$excess_flat.y
  v <- z$excess_vary.x-z$excess_vary.y
  bygroup <- function(g) {
    pick <- if(g=="all") rep(TRUE,nrow(z)) else z$law==g
    do.call(rbind,lapply(c("constant","varying","interaction"),function(s) {
      dx <- switch(s,constant=u,varying=v,interaction=v-u)
      a1 <- tapply(dx[pick],z$rep[pick],mean)
      se <- sd(a1)/sqrt(length(a1))
      h <- qt(.975,length(a1)-1L)*se
      data.frame(a,b,law=g,scale=s,gap=mean(a1),se,lo=mean(a1)-h,hi=mean(a1)+h)
    }))
  }
  do.call(rbind,lapply(c("all",unique(z$law)),bygroup))
}
z <- rbind(cmp("exAL_constant_global","AL_constant_raw"),
           cmp("exAL_constant_raw","AL_constant_raw"),
           cmp("exAL_log_global","AL_log_raw"),
           cmp("exAL_log_standardized","AL_log_raw"),
           cmp("exAL_log_raw","AL_log_raw"),
           cmp("AL_log_raw","AL_constant_raw"),
           cmp("exAL_log_global","exAL_constant_global"),
           cmp("exAL_log_standardized","exAL_constant_global"),
           cmp("exAL_log_standardized","AL_constant_raw"),
           cmp("exAL_log_global","AL_constant_raw"))
write.csv(z,file.path(args[3],"paired_scales.csv"),row.names=FALSE)
print(subset(z,law=="all"),digits=5,row.names=FALSE)
