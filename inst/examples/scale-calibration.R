# Demonstration only. Increase draws and B before interpreting tail estimates.
library(exdqlm)
set.seed(79)
x <- seq(-1,1,length.out=60)
X <- cbind(1,x)
y <- x+exp(.3*x)*rnorm(length(x))
f <- exalStaticLDVB(y,X,.3,al.ind=TRUE,scale_model=exal_scale("log",Z=cbind(x)),
                      n.samp=60,verbose=FALSE,max_iter=500)
stopifnot(f$converged)
# Optional correction leaves the fit intact. The default raw method is
# appropriate when no correction is warranted by held-out comparisons.
a <- exal_calibrate(f,"standardized")
print(head(predict(a)))
ix <- c(15,30,45)
u <- exal_uncertainty(a,B=9,newdata=X[ix,],future_scale=cbind(x=x[ix]),seed=12)
print(u)

# Prefix-only issued forecasts. The relative scales are external inputs.
# This example uses known future values that do not depend on future y.
issue <- function(prefix,i,h,p) {
  m <- polytrendMod(1,0,1)
  r <- function(j) exp(.3*sin(j/6))
  fit <- exdqlmLDVB(prefix,p,m,1,scale_model=exal_scale("known",offset=r(seq_len(i))),
                    evolution=matrix(.02),dqlm.ind=TRUE,n.samp=20,verbose=FALSE,
                    vb_control=list(max_iter=500))
  stopifnot(fit$converged)
  z <- predict(fit,i,max(h),matrix(1),matrix(1),future_evolution=matrix(.02),
               future_scale=r(i+seq_len(max(h))),return.draws=TRUE,joint_path=TRUE)
  data.frame(raw_q=z$ff[h],spread=r(i+h))
}
record <- exal_rolling(y,seq(12,54,3),1:2,issue,.3,reporting_lag=1)
frozen <- exal_calibrate(record,"standardized",as_of=42)
test <- subset(record,origin>=42)
print(exal_score(frozen,test,as_of=60)[,c("origin","horizon","raw_loss","corrected_loss")])
print(exal_uncertainty(frozen,B=9,newdata=test,block_length=6,seed=471))

# Separate model-based root example. Gaussian AR(1) with known innovation
# scale, no intercept and unknown slope, evaluated at random last observations.
ar_fit <- function(z) {
  lag <- head(z,-1)
  list(phi=sum(lag*tail(z,-1))/sum(lag^2),last=tail(z,1))
}
sim <- function(fit) as.numeric(arima.sim(list(ar=fit$phi),n=100))
model <- ar_fit(sim(list(phi=.55)))
point <- function(fit) fit$phi*fit$last+qnorm(.3)
oracle <- function(fit,z) fit$phi*tail(z,1)+qnorm(.3)
print(exal_trajectory(model,sim,ar_fit,point,oracle,B=19,seed=19)[c("lower","upper")])
