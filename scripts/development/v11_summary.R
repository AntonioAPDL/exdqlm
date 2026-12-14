# Paired history is the replication unit. Other comparisons are exploratory.
out <- commandArgs(TRUE)[1]
read <- function(template,fn) do.call(rbind,lapply(1:12,function(i)
  fn(file.path(out,sprintf(template,i)))))
z <- read("scores%02d.rds",readRDS)
fits <- read("fits%02d.csv",read.csv)
writeout <- function(x,name) write.csv(x,file.path(out,paste0(name,".csv")),row.names=FALSE)
writeout(fits,"diagnostics")
stopifnot(nrow(z)==12*2*9*60*5*7,all(is.finite(z$corrected_loss)))
tab <- aggregate(cbind(corrected_loss,bias,prob_sq,before,shifted,order_repair)~
                   i+method_id+variant+horizon+level+scale,z,mean)
writeout(tab,"level_by_scale")
lo <- z[z$level==.05,]; hi <- z[z$level==.95,]
key <- c("i","method_id","variant","origin","horizon","scale")
stopifnot(all(lo[key]==hi[key]),all(lo$corrected<=hi$corrected))
lo$below <- lo$y<lo$corrected; lo$above <- lo$y>hi$corrected
lo$width <- hi$corrected-lo$corrected
lo$mid <- (hi$corrected+lo$corrected)/2
lo$interval_score <- lo$width+20*(pmax(0,lo$corrected-lo$y)+pmax(0,lo$y-hi$corrected))
writeout(aggregate(cbind(mid,width,below,above,interval_score)~i+method_id+variant+horizon+scale,lo,mean),
         "central90")
z$tail <- ifelse(z$level%in%c(.05,.95),z$corrected_loss,NA)
summ <- function(by) {
  a <- aggregate(cbind(corrected_loss,prob_sq,before,shifted,order_repair)~i+method_id+variant,by,mean)
  b <- aggregate(tail~i+method_id+variant,by,mean)
  merge(a,b,by=c("i","method_id","variant"))
}
d <- summ(z)
writeout(d,"histories")
writeout(aggregate(cbind(corrected_loss,tail,prob_sq,before,shifted,order_repair)~method_id+variant,d,mean),
         "means")
pairs <- function(d,target,kind) {
  ref <- d[d$method_id=="AL" & d$variant=="raw",]
  cand <- d[d$method_id=="exAL" & d$variant=="standardized",]
  stopifnot(nrow(ref)==12,identical(cand$i,ref$i))
  gap <- cand[[target]]-ref[[target]]
  rel <- gap+.01*ref[[target]]
  se <- sd(gap)/sqrt(length(gap))
  data.frame(kind,target,AL=mean(ref[[target]]),exAL=mean(cand[[target]]),delta=mean(gap),
    pct=100*mean(gap)/mean(ref[[target]]),mcse=se,lower=mean(gap)-qt(.975,11)*se,
    upper=mean(gap)+qt(.975,11)*se,
    upper_vs_one_percent_gain=mean(rel)+qt(.975,11)*sd(rel)/sqrt(12))
}
rows <- lapply(c(0,1,3,5,10,20),function(h) {
  dat <- if(h==0) d else summ(z[z$horizon==h,])
  do.call(rbind,lapply(c("corrected_loss","tail"),function(target)
    pairs(dat,target,if(h==0)"overall" else as.character(h))))
})
a <- do.call(rbind,rows)
print(a)
writeout(a,"prespecified")
print(table(fits$ok))
