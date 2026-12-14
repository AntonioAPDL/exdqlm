# Run from source root: Rscript scripts/development/v11_recursive.R OUT 3
library(exdqlm)
args <- commandArgs(TRUE)
out <- args[1]
dir.create(out,showWarnings=FALSE,recursive=TRUE)
Rcpp::sourceCpp("scripts/development/v11_recursive.cpp",
                cacheDir=file.path(tempdir(),"pilot"))
tau <- c(.05,.10,.25,.50,.75,.90,.95)
H <- c(1,3,5,10,20)
tr <- 31:300
orig <- c(300:429,450:509)
M <- 2048L
# Verify shifted, crossing, and mixed cases against scalar R calculations.
set.seed(912000)
B <- matrix(rnorm(4*7*16),4)
init <- matrix(0,1,3)
d <- seq(-.1,.1,length.out=7)
P <- pilot_paths(B,init,matrix(runif(1280),64),d,FALSE,10)
first <- apply(matrix(B[1,],7),2,function(z) isoreg(tau,z+d)$yf)
scalar <- function(q) {
  u <- (1:32-.5)/32
  a <- approx(tau,q,u,rule=2)$y
  L <- u<.05; R <- u>.95
  a[L] <- q[1]+min(10,(q[2]-q[1])/log(2))*log(u[L]/.05)
  a[R] <- q[7]-min(10,(q[7]-q[6])/log(2))*log((1-u[R])/.05)
  a
}
ref <- quantile(rep(apply(first,2,scalar),4),tau,type=8)
stopifnot(max(abs(P[1,1:7]-ref))<1e-12,all(P[,10]==H))
print(max(abs(P[1,1:7]-ref)))
one <- function(i) {
  set.seed(912000+i)
  y <- numeric(529)
  S <- matrix(0,length(y),2)
  for(t in 4:length(y)) y[t] <- .55*y[t-1]+.7*sin(y[t-3])+(.45+.35*(y[t-2]>0))*rnorm(1)
  for(t in 2:length(y)) {
    S[t,1] <- tanh(.45*S[t-1,1]+.6*y[t-1])
    S[t,2] <- tanh(-.5*S[t-1,2]+S[t,1])
  }
  design <- function(t) cbind(bias=1,lag=y[t-1],h1=S[t,1],h2=S[t,2])
  U <- matrix(runif(64*20*length(orig)),64)
  oracle <- lapply(450:509,function(t) {
    z <- matrix(0,M,23)
    z[,1:3] <- rep(y[(t-2):t],each=M)
    for(j in 4:23) z[,j] <- .55*z[,j-1]+.7*sin(z[,j-3])+(.45+.35*(z[,j-2]>0))*rnorm(M)
    apply(z[,3+H],2,sort)
  })
  results <- list()
  diag <- list()
  for(id in c("AL","exAL")) {
    fits <- lapply(seq_along(tau),function(k) {
      for(K in c(192,384,768)) {
        set.seed(940000+10*i+k)
        f <- exalStaticLDVB(y[tr],design(tr),tau[k],al.ind=id=="AL",verbose=FALSE,
             scale_model=exal_scale("log",Z=cbind(high=as.numeric(y[tr-2]>0)),nodes=K),
             max_iter=1500,n.samp=16,tol=1e-5)
        g <- f$diagnostics
        ok <- f$converged && !g$grid_warning && !length(g$spd_repairs) && !isTRUE(g$scale_stalled)
        diag[[length(diag)+1L]] <<- data.frame(i,id,k,K,iter=f$iter,ok,converged=f$converged,
           flagged=g$grid_warning,ess=g$shape_node_ess,repairs=length(g$spd_repairs),
           stalled=isTRUE(g$scale_stalled))
        if(ok) break
      }
      f
    })
    b <- vapply(fits,function(f) f$qbeta$m,numeric(4))
    beta <- matrix(aperm(simplify2array(lapply(fits,function(f) as.matrix(f$samp.beta))),
                         c(2,3,1)),4)
    q <- design(tr)%*%b
    threshold <- median(q[,5]-q[,3])
    issue <- function(sel,delta=numeric(7),scaled=FALSE) {
      o <- orig[sel]
      m <- pilot_paths(beta,cbind(y[o],S[o,]),U[,rep(sel-1,each=20)*20+1:20],
                       delta,scaled,10*sd(y[tr]))
      a <- rep(o,each=35)
      h <- rep(m[,10],each=7)
      data.frame(i,origin=a,training_end=300,horizon=h,target_time=a+h,available_time=a+h,
           level=rep(tau,length(a)/7),y=y[a+h],method_id=id,raw_q=as.vector(t(m[,1:7])),
           spread=rep(pmax(1e-6,m[,5]-m[,3]),each=7),lag=as.numeric(y[a]>0),
           scale=as.numeric(y[a-1]>0),before=rep(m[,8],each=7),shifted=rep(m[,9],each=7))
    }
    raw <- issue(seq_along(orig))
    cal <- subset(raw,origin<430)
    test <- subset(raw,origin>=450)
    run <- function(x,method,label=method) {
      cc <- cal
      mass <- NULL
      if(label%in%c("lag","spread")) {
        cc$regime <- if(label=="lag") cc$lag else cc$spread>threshold
        x$regime <- if(label=="lag") x$lag else x$spread>threshold
        mass <- 50
      }
      fit <- exal_calibrate(cc,method,as_of=449,lead_ends=c(1,7,30),regime_mass=mass)
      tmp <- predict(fit,x,monotone=FALSE)$corrected
      z <- exal_score(fit,x,529,TRUE)
      z$regime <- NULL
      z$variant <- label
      z$order_repair <- abs(tmp-z$corrected)>1e-12
      z$bias <- z$corrected_hit-z$level
      z$F <- NA_real_
      for(j in 1:60) for(k in 1:5) {
        idx <- (j-1)*35+(k-1)*7+1:7
        a <- z$corrected[idx]
        t <- 449+j
        stopifnot(!is.unsorted(a),all(z$origin[idx]==t),all(z$horizon[idx]==H[k]))
        z$F[idx] <- if(k==1) pnorm(a,.55*y[t]+.7*sin(y[t-2]),.45+.35*(y[t-1]>0)) else
          findInterval(a,oracle[[j]][,k])/M
      }
      z$prob_sq <- (z$F-z$level)^2-ifelse(z$horizon==1,0,z$F*(1-z$F)/(M-1))
      results[[paste(id,label)]] <<- z
    }
    for(m in c("raw","global","standardized","risk")) run(test,m)
    for(m in c("lag","spread")) run(test,"global",m)
    for(m in c("training","transition","scaled_transition")) {
      ix <- if(m=="training") tr else 301:430
      q <- design(ix)%*%b
      sc <- m=="scaled_transition"
      r <- if(sc) pmax(1e-6,q[,5]-q[,3]) else 1
      delta <- vapply(1:7,function(k) quantile((y[ix]-q[,k])/r,tau[k],type=1),numeric(1))
      run(issue(which(orig>=450),delta,sc),"raw",m)
    }
    saveRDS(list(y=y,beta=beta,b=b,U=U,raw=raw),file.path(out,sprintf("forecast_%02d_%s.rds",i,id)))
  }
  z <- do.call(rbind,results)
  stopifnot(nrow(z)==18*60*35,all(is.finite(z$prob_sq)))
  saveRDS(z,file.path(out,sprintf("scores%02d.rds",i)))
  write.csv(do.call(rbind,diag),file.path(out,sprintf("fits%02d.csv",i)),row.names=FALSE)
  cat("Finished history",i,"\n")
  TRUE
}
jobs <- parallel::mclapply(1:12,one,mc.cores=as.integer(args[2]),mc.set.seed=FALSE,
                           mc.preschedule=FALSE)
stopifnot(all(vapply(jobs,isTRUE,logical(1))))
