library(exdqlm)
out <- commandArgs(TRUE)[1]
dir.create(out,showWarnings=FALSE,recursive=TRUE)
options(exdqlm.scale_backend="cpp")
set.seed(982137)
x <- seq(-1,1,length.out=200)
X <- cbind(1,x)
r <- 1+.5*x
y <- 1+2*x+r*rnorm(200)
z <- do.call(rbind,lapply(c(.05,.10,.25,.50,.75,.90,.95),function(p) {
 truth <- 1+2*x+r*qnorm(p)
 do.call(rbind,lapply(c(TRUE,FALSE),function(al){
  f <- exalStaticLDVB(y,X,p,al.ind=al,
      scale_model=exal_scale("affine",Z=cbind(x),bounds=c(-.95,.95),support=c(-1,1),nodes=192),
      n.samp=5,max_iter=1500,tol=1e-6,verbose=FALSE)
  ok <- f$converged && !f$diagnostics$grid_warning
  q <- exal_quantile(f)
  raw_sd <- sqrt(rowSums((X%*%f$qbeta$V)*X))
  z <- predict(exal_calibrate(f,"standardized"))$corrected
  data.frame(model=if(al)"AL" else "exAL",p,x,y,truth,q,standardized=z,
               raw_error=q-truth,corrected_error=z-truth,
               raw_lower=q-qnorm(.975)*raw_sd,raw_upper=q+qnorm(.975)*raw_sd,
               true_scale=r,fitted_scale=1+x*f$observation_scale$q$m,
               passed=ok,shape_ess=f$diagnostics$shape_node_ess,scale_ess=f$diagnostics$affine_node_ess)
 }))
}))
write.csv(z,file.path(out,"example.csv"),row.names=FALSE)
stopifnot(all(z$passed))
png(file.path(out,"example.png"),width=1840,height=1410,res=165)
par(mfrow=c(3,3),mar=c(2.8,3.4,1.4,.5),oma=c(3,0,3,0),las=1,bty="l",
  mgp=c(1.9,.55,0),tcl=-.22,cex=.87,col.axis="#324655",col.lab="#324655")
colors <- c("#162D42","#077977","#C65320","#704DA4")
for(model in c("AL","exAL","scale")) for(p in c(.1,.5,.9)) {
  d <- z[z$p==p & z$model=="AL",]
  e <- z[z$p==p & z$model=="exAL",]
  draw <- if(model=="AL") d else e
  if(model!="scale") {
   plot(x,y,type="n",xlab="",ylab=if(p==.1)paste(model,"quantile") else "",
        ylim=range(y,z$raw_lower,z$raw_upper),main=if(model=="AL")paste0(100*p,"th percentile") else "")
   polygon(c(x,rev(x)),c(draw$raw_lower,rev(draw$raw_upper)),col="#C7DAEB",border=NA)
   points(x,y,pch=16,cex=.44,col="#BFC4C9")
   lines(x,draw$truth,col=colors[1],lwd=2)
   lines(x,draw$q,col=if(model=="AL")colors[2] else colors[3],lwd=2,lty=2)
   lines(x,draw$standardized,col=colors[4],lwd=2,lty=4)
  } else {
   plot(x,r,type="l",col=colors[1],lwd=2,ylim=range(r,z$fitted_scale),
        xlab="",ylab=if(p==.1)"Relative scale" else "")
   lines(x,d$fitted_scale,col=colors[2],lwd=2,lty=2)
   lines(x,e$fitted_scale,col=colors[3],lwd=2,lty=2)
  }
}
mtext("Affine Gaussian design   /   200 observations over x in [-1, 1]",3,outer=TRUE,
      line=.9,cex=1.1,font=2,col=colors[1])
mtext("Blue shading shows 95% pointwise LDVB intervals for the raw working signal only.",1,outer=TRUE,line=.0,cex=.8)
par(fig=c(0,1,0,1),mar=c(0,0,0,0),new=TRUE)
plot.new()
legend("bottom",legend=c("Truth","AL","exAL","Standardized shift"),col=colors,lty=c(1,2,2,4),
        lwd=2,horiz=TRUE,bty="n",cex=.9)
invisible(dev.off())
