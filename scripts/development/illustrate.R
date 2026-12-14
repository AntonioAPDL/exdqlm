# Affine Gaussian toy example. All fitted curves use the same observations.
library(exdqlm)
args <- commandArgs(TRUE)
out <- args[1]
dir.create(out, showWarnings=FALSE, recursive=TRUE)
set.seed(123)
x <- seq(-1,1,length.out=200)
X <- cbind(1,x)
r <- 1+.5*x
y <- 1+2*x+r*rnorm(length(x))
pgrid <- c(.05,.10,.25,.5,.75,.90,.95)
sm <- exal_scale("affine",Z=cbind(x),bounds=c(-.95,.95),support=c(-1,1),nodes=96)
result <- do.call(rbind,lapply(pgrid,function(p) {
  q <- 1+2*x+r*qnorm(p)
  fit <- function(al) exalStaticLDVB(y,X,p,al.ind=al,scale_model=sm,n.samp=10,
                                    max_iter=1500,tol=1e-6,verbose=FALSE)
  a <- fit(TRUE)
  b <- fit(FALSE)
  stopifnot(a$converged,b$converged)
  data.frame(p,x,y,true=q,AL=predict(a),raw=predict(b),
     global=predict(exal_calibrate(b,"global"))$corrected,
     standardized=predict(exal_calibrate(b,"standardized"))$corrected,
     shape_ess=b$diagnostics$shape_node_ess,delta_AL=a$observation_scale$q$m)
}))
write.csv(result,file.path(out,"toy.csv"),row.names=FALSE)
png(file.path(out,"toy.png"),width=1950,height=900,res=160)
par(mfrow=c(1,3),mar=c(3.5,3.5,1.5,.8),oma=c(2,0,3,0),las=1,mgp=c(2.1,.55,0),
    fg="#334155",col.axis="#475569",col.lab="#334155",bty="l",tcl=-.2)
cols <- c("#172A41","#028478","#BC5322","#6E50AE")
for(p in c(.1,.5,.9)) {
  z <- result[result$p==p,]
  plot(x,y,xlab="Predictor x",ylab=if(p==.1)"Response" else "",
       pch=16,col="#CBD5E1",cex=.58,main=paste(100*p,"percentile"),ylim=range(y,result$true))
  for(i in 1:4) lines(x,z[[c("true","AL","raw","standardized")[i]]],
                        col=cols[i],lwd=c(2.3,2,1.8,2)[i],lty=c(1,1,3,2)[i])
}
mtext("Affine Gaussian toy example    /    200 shared observations",outer=TRUE,side=3,font=2,line=.6)
par(fig=c(0,1,0,1),mar=c(0,0,0,0),new=TRUE)
plot.new()
legend("bottom",legend=c("Truth","AL","Raw exAL","Standardized exAL"),col=cols,lty=c(1,1,3,2),lwd=2,horiz=TRUE,bty="n")
invisible(dev.off())
