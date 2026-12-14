# Explicit within-data differences. Keep paired clusters intact across all levels and laws.
args <- commandArgs(TRUE)
d <- read.csv(args[1])
out <- args[2]
cmp <- function(a,b) {
  u <- d[d$method==a,]; v <- d[d$method==b,]
  z <- merge(u,v,by=c("law","p","rep"))
  stopifnot(nrow(z)==nrow(u),nrow(z)==nrow(v))
  do.call(rbind,lapply(c("overall","hetero",unique(z$law)),function(g) {
    k <- if(g=="overall") rep(TRUE,nrow(z)) else if(g=="hetero") z$law!="normal_flat" else z$law==g
    diff <- tapply((z$excess.x-z$excess.y)[k],z$rep[k],mean)
    se <- sd(diff)/sqrt(length(diff))
    data.frame(a,b,g,delta=mean(diff),se,lo=mean(diff)-qt(.975,length(diff)-1)*se,
      hi=mean(diff)+qt(.975,length(diff)-1)*se,total_pct=100*mean(diff)/mean(z$check.y[k]))
  }))
}
d$check <- d$excess+d$oracle_score
ans <- rbind(cmp("AL_log_raw","AL_constant_raw"),cmp("exAL_log_raw","AL_log_raw"),
             cmp("exAL_log_global","exAL_log_raw"),cmp("exAL_log_global","AL_log_raw"),
             cmp("exAL_log_standardized","AL_log_raw"),cmp("exAL_log_standardized","exAL_log_global"),
             cmp("exAL_log_global","QR"))
write.csv(ans,file.path(out,"contrasts.csv"),row.names=FALSE)
sel <- subset(ans,a=="exAL_log_standardized" & b=="AL_log_raw")
labels <- c(overall="All settings",hetero="Varying scale only",normal_flat="Gaussian, constant scale",
            normal_affine="Gaussian, affine scale",normal_log="Gaussian, log scale",
            AL_log="AL",exAL_log="exAL",t4_log="Student t (4 df)",skew_switch="Changing skewness",
            lognormal="Lognormal",normal_nonlinear="Gaussian, nonlinear quantile")
sel <- sel[match(names(labels),sel$g),]
png(file.path(out,"contrasts.png"),width=1710,height=1150,res=160)
par(mar=c(4.6,13,4.4,2),mgp=c(2.5,.5,0),tcl=-.25,las=1,bty="n",fg="#334155",col.axis="#334155")
y <- rev(seq_len(nrow(sel)))
plot(sel$delta*1000,y,yaxt="n",xlab="Difference in test check loss (x 1,000)",ylab="",
     xlim=range(sel$lo,sel$hi)*1050,ylim=c(.3,11.8),type="n")
abline(v=axTicks(1),col="#E2E8F0")
abline(v=0,col="#334155",lwd=1.4)
abline(h=9.5,col="#CBD5E1")
axis(2,at=y,labels=labels,tick=FALSE,cex.axis=.92)
co <- ifelse(sel$delta<0,"#007C76","#B54F27")
segments(sel$lo*1000,y,sel$hi*1000,y,col=co,lwd=2)
points(sel$delta*1000,y,pch=19,col=co,cex=1.2)
mtext("Standardized exAL compared with uncorrected AL",side=3,adj=0,line=2.6,font=2,cex=1.12)
mtext("Both use estimated log scale. Bars show pointwise 95% paired Monte Carlo intervals.",
      side=3,adj=0,line=1,cex=.83)
mtext("Lower loss for exAL",side=1,adj=0,line=3.6,col="#007C76",cex=.88)
mtext("Lower loss for AL",side=1,adj=1,line=3.6,col="#B54F27",cex=.88)
invisible(dev.off())
