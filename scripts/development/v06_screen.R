# Run Rscript scripts/development/v06_screen.R /fresh/out 2 12 [models|controls|verify]
library(exdqlm)
options(exdqlm.scale_backend="cpp")
args <- commandArgs(TRUE)
control <- if(length(args)>3) match.arg(args[4],c("models","controls","verify"))=="controls" else FALSE
verify <- length(args)>3 && args[4]=="verify"
out <- args[1]; workers <- as.integer(args[2]); B <- as.integer(args[3])
dir.create(out,showWarnings=FALSE,recursive=TRUE)
stopifnot(as.character(packageVersion("exdqlm"))=="1.1.2.9000",workers>=1,B>=1)
laws <- c("Gaussian","AL","exAL","t4","reverse_skew","mixture","contamination")
links <- c("constant","affine","log","quadratic","seasonal")
tau <- c(.05,.10,.25,.5,.75,.90,.95)
cells <- rbind(data.frame(panel="repeat",law="Gaussian",link="log",n=250,id=seq_len(B)),
  data.frame(panel="size",law="Gaussian",link="affine",n=c(100,500,5000),id=0),
  data.frame(panel="factorial",expand.grid(law=laws,link=links,stringsAsFactors=FALSE),n=250,id=0),
  data.frame(panel="size",law=rep(laws,2),link=rep(links,length.out=14),n=rep(c(50,1000),each=7),id=0))
cells$seed <- 862400+1000*match(cells$law,laws)+100*match(cells$n,sort(unique(cells$n)))+cells$id
if(verify) cells <- subset(cells,panel=="repeat")
write.csv(cells,file.path(out,"manifest.csv"),row.names=FALSE)
capture.output(sessionInfo(),file=file.path(out,"session.txt"))
# Return probability and lower partial moment E[(u-Z)+] in response units.
mom <- function(u,law,x) {
  gaussian <- function(u,m,s) {
    t <- (u-m)/s
    cbind(pnorm(t),s*(t*pnorm(t)+dnorm(t)))
  }
  switch(law,
    Gaussian=gaussian(u,0,1),
    mixture=.65*gaussian(u,-.7,.65)+.35*gaussian(u,1.3,.5),
    contamination=.95*gaussian(u,0,1)+.05*gaussian(u,0,5),
    t4=cbind(pt(u,4),u*pt(u,4)+(4+u*u)*dt(u,4)/3),
    reverse_skew={
      alt <- x>0
      t <- ifelse(alt,1-u,1+u)
      a <- log(pmax(t,1e-300))+0.5
      below <- t*pnorm(a)-pnorm(a-1)
      cbind(ifelse(alt,pnorm(-a),pnorm(a)),ifelse(alt,below+1-t,below))
    },
    AL=,exAL={
      a <- .4; b <- 1-a
      if(law=="AL") {
        left <- a*exp(b*pmin(0,u)); right <- b*exp(-a*pmax(0,u))
        return(cbind(ifelse(u<0,left,1-right),
                     ifelse(u<0,left/b,a/b+u-b/a+right/a)))
      }
      h <- 1; k <- pmax(u/h,0); w <- 2*pnorm(k)-1
      L <- 2*exp(b*u+(b*h)^2/2+pnorm(-k-b*h,log.p=TRUE))
      R <- 2*exp(-a*pmax(u,0)+(a*h)^2/2)*(pnorm(k-a*h)-pnorm(-a*h))
      cbind(w+a*L-b*R,a*L/b+w*(u+a/b-b/a)-2*h*(dnorm(0)-dnorm(k))+b*R/a)
    })
}
sig <- function(law) switch(law,Gaussian=1,AL=sqrt(1/.4^2+1/.6^2),
 exAL=sqrt(1/.4^2+1/.6^2+1-2/pi),t4=sqrt(2),reverse_skew=sqrt(exp(1)-1),
 mixture=sqrt(.65*(.65^2+.7^2)+.35*(.5^2+1.3^2)),contamination=sqrt(2.2))
mu <- function(law) switch(law,AL=1/.4-1/.6,exAL=1/.4-1/.6+sqrt(2/pi),0)
generate <- function(law,x) {
 n <- length(x)
 switch(law,Gaussian=rnorm(n), AL=rexp(n,.4)-rexp(n,.6),
 exAL=rexp(n,.4)-rexp(n,.6)+abs(rnorm(n)),t4=rt(n,4),
 reverse_skew=(exp(rnorm(n)-.5)-1)*ifelse(x>0,-1,1),
 mixture=ifelse(runif(n)<.65,rnorm(n,-.7,.65),rnorm(n,1.3,.5)),
 contamination=rnorm(n)*ifelse(runif(n)<.95,1,5))
}
relative <- function(x,link) switch(link,constant=rep(1,length(x)),affine=1+.5*x,
 log=exp(.5*x),quadratic=.6+1.2*x*x,seasonal=1+.45*sin(2*pi*x))
# Check partial moment derivative and full integral at selected arguments.
for(law in laws) for(x in c(-1,1)) for(u in c(-2,-.2,.2,2)) {
  v <- mom(u,law,x)
  integral <- integrate(function(z) mom(z,law,rep(x,length(z)))[,1],-Inf,u,
                         rel.tol=1e-8,subdivisions=500)$value
  stopifnot(abs(v[2]-integral)<1e-6)
}
correct <- getFromNamespace(".scale_correction","exdqlm")
make <- function(index) {
 a <- cells[index,]; law <- a$law; link <- a$link; n <- a$n
 path <- file.path(out,sprintf("%s_%s_%s_%d_%02d.rds",if(control)"controls" else "unit",law,link,n,a$id))
 if(file.exists(path)) return(TRUE)
 set.seed(a$seed)
 x <- runif(n,-1,1); z <- generate(law,x)
 y <- 1+2*x+relative(x,link)*(z-mu(law))/sig(law)
 X <- cbind(1,x); Z <- cbind(x)
 g <- (seq_len(200)-.5)/100-1
 A <- cbind(1,g); colnames(A) <- colnames(X); G <- cbind(x=g)
 s <- relative(g,link)/sig(law); center <- 1+2*g-s*mu(law)
 fold <- sample(rep(1:2,length.out=n))
 probs <- if(a$id>0) c(.05,.5,.95) else tau
 rows <- list(); curves <- list()
 # Shared likelihood controls with log-scale predictor x. Equal simulation budget.
 if(control) {
   locscale <- function(t4) {
     b <- lm.fit(X,y)$coefficients
     likelihood <- function(par) {
       m <- drop(X%*%par[1:2]); logS <- drop(X%*%par[3:4])
       r <- (y-m)*exp(-logS)
       sum(logS - if(t4) dt(r,4,log=TRUE) else dnorm(r,log=TRUE))
     }
     v <- optim(c(b,log(sd(y-drop(X%*%b))),0),likelihood,method="L-BFGS-B",
             lower=c(-Inf,-Inf,-10,-4),upper=c(Inf,Inf,10,4),control=list(maxit=400))
     if(v$convergence!=0) stop("Location-scale optimizer failed")
     list(m=drop(A%*%v$par[1:2]),s=exp(drop(A%*%v$par[3:4])),r=exp(drop(X%*%v$par[3:4])))
   }
   timed <- function(f) {
     st <- proc.time()[3]; value <- tryCatch(f(),error=identity)
     list(value=value,seconds=proc.time()[3]-st)
   }
   ga <- timed(function()locscale(FALSE)); tt <- timed(function()locscale(TRUE))
   # Bagged randomized regression trees. Average leaf CDFs before inversion.
   forest <- timed(function(){
     leaf <- max(6L,ceiling(sqrt(n)))
     walk <- function(j,at,depth=0L) {
       if(!length(at)) return(invisible(NULL))
       if(length(j)<2*leaf || depth>=9) {
         W[at,j] <<- W[at,j,drop=FALSE]+1/length(j)
         return(invisible(NULL))
       }
       j <- j[order(x[j])]
       cut <- unique(sample.int(length(j)-2L*leaf+1L,4L,replace=TRUE)+leaf-1L)
       sy <- cumsum(y[j]); gain <- sy[cut]^2/cut+(sum(y[j])-sy[cut])^2/(length(j)-cut)
       k <- cut[which.max(gain)]; left <- g[at]<=(x[j[k]]+x[j[k+1]])/2
       walk(j[seq_len(k)],at[left],depth+1L)
       walk(j[-seq_len(k)],at[!left],depth+1L)
     }
     W <- matrix(0,length(g),n)
     for(b in 1:16) walk(sample.int(n,floor(.8*n)),seq_along(g))
     stopifnot(max(abs(rowSums(W)-16))<1e-8)
     ix <- order(y)
     ans <- t(apply(W[,ix,drop=FALSE],1,function(w)
        y[ix[findInterval(probs*16,cumsum(w),left.open=TRUE)+1L]]))
     ans
   })
 }
 for(p in probs) {
   qfun <- function(v) uniroot(function(q) mom(q,law,v)[1]-p,c(-100,100),tol=1e-11)$root
   qq <- ifelse(g>0,qfun(1),qfun(-1))
   truth <- center+s*qq
   score <- function(y) {
     u <- (y-center)/s; m <- mom(u,law,g)
     list(loss=s*(m[,2]+p*(mu(law)-u)),hit=m[,1])
   }
   ref <- score(truth)
   stopifnot(max(abs(ref$hit-p))<1e-8)
   add <- function(name,pred,seconds,status="ok",nodes=NA,iter=NA,attempts=1) {
     good <- identical(status,"ok") && length(pred)==length(g) && all(is.finite(pred))
     if(!good) {pred <- g*NA; if(status=="ok") status <- "invalid prediction"}
     ev <- score(pred); e <- pred-truth
     if(good) stopifnot(min(ev$loss-ref$loss)>-1e-8)
     j <- length(rows)+1
     rows[[j]] <<- data.frame(p,method=name,seconds,status,nodes,iter,attempts,
       loss=mean(ev$loss),excess=mean(ev$loss-ref$loss),oracle=mean(ref$loss),
       mse=mean(e^2),bias=mean(e),hit=mean(ev$hit),abs_pp=100*mean(abs(ev$hit-p)),
       left=mean(ev$hit[g<0]),right=mean(ev$hit[g>0]))
     curves[[j]] <<- pred
   }
   if(control) {
     fallback <- function(key,f,base=NULL) {
       r <- timed(function(){
         if(!is.null(base) && inherits(base$value,"error")) stop(conditionMessage(base$value))
         f()
       })
       elapsed <- r$seconds+if(is.null(base))0 else base$seconds
       if(inherits(r$value,"error")) add(key,NULL,elapsed,conditionMessage(r$value))
       else add(key,r$value,elapsed)
     }
     qrpred <- function(w) drop(A%*%quantreg::rq.fit.br(X*w,y*w,tau=p)$coefficients)
     fallback("QR",function()qrpred(1))
     fallback("feasibleQR",function()qrpred(1/ga$value$r),ga)
     fallback("oracleQR",function()qrpred(1/relative(x,link)))
     fallback("Gaussian",function()ga$value$m+qnorm(p)*ga$value$s,ga)
     fallback("Student4",function()tt$value$m+qt(p,4)*tt$value$s,tt)
     fallback("forest",function()forest$value[,match(p,probs)],forest)
     fallback("spline",function(){
       basis <- splines::ns(x,df=4,Boundary.knots=c(-1,1))
       b <- quantreg::rq.fit.br(cbind(1,basis),y,p)$coefficients
       drop(cbind(1,predict(basis,g))%*%b)
     })
     next
   }
   configs <- c("log",if(law=="Gaussian" && (a$id==0 || verify)) "constant",
       if(law=="Gaussian" && link=="affine") "affine")
   for(al in c(TRUE,FALSE)) for(kind in configs) {
     family <- if(al)"AL" else "exAL"
     fit <- function(i) {
       st <- proc.time()[3]
       nodes <- if(al && kind!="affine") 32L else if(n<=250) 96L else if(n<=1000) 192L else 384L
       for(try_id in 1:2) {
         sm <- switch(kind,constant=exal_scale(nodes=nodes),
          log=exal_scale("log",Z=Z[i,,drop=FALSE],extrapolate=TRUE,nodes=nodes),
          affine=exal_scale("affine",Z=Z[i,,drop=FALSE],bounds=c(-.95,.95),support=c(-1,1),nodes=nodes))
         f <- tryCatch(exalStaticLDVB(y[i],X[i,],p,al.ind=al,scale_model=sm,n.samp=2,
                        max_iter=if(try_id==1)500 else 1500,tol=1e-5,verbose=FALSE),error=identity)
         ok <- !inherits(f,"error")
         status <- if(!ok) conditionMessage(f) else if(!f$converged) "nonconverged" else if(f$diagnostics$grid_warning) "grid" else if(length(f$diagnostics$spd_repairs)) "precision repair" else "ok"
         if(status=="ok" || try_id==2) break
         if(status=="grid") nodes <- min(768L,nodes*2L)
       }
       refit <- function(X,Z) {
         if(!ok) return(list(m=rep(NA_real_,nrow(X)),r=rep(NA_real_,nrow(X))))
         v <- f$observation_scale$q
         list(m=drop(X%*%f$qbeta$m),r=switch(kind,constant=rep(1,nrow(X)),
           affine=1+drop(Z%*%v$m),log=exp(drop(Z%*%v$m)+rowSums((Z%*%v$V)*Z)/2)))
       }
       list(train=refit(X,Z),test=refit(A,G),status=status,nodes=nodes,
            iter=if(ok)f$iter else NA,attempts=try_id,time=proc.time()[3]-st)
     }
     full <- fit(seq_len(n))
     protocols <- "train"
     if(a$id>0 && kind=="log") {
       fit1 <- fit(which(fold==1)); fit2 <- fit(which(fold==2))
       protocols <- c("train","split","cross")
     }
     for(plan in protocols) {
       f <- if(plan=="split")fit1 else full
       train <- f$train; i <- if(plan=="split") which(fold==2) else seq_len(n)
       if(plan=="cross") {
         for(k in c("m","r")) train[[k]] <- ifelse(fold==1,fit2$train[[k]],fit1$train[[k]])
         f$time <- f$time+fit1$time+fit2$time
         f$attempts <- f$attempts+fit1$attempts+fit2$attempts
         if(fit1$status!="ok" || fit2$status!="ok") f$status <- "fold failed"
       }
       for(method in c("raw","global",if(kind!="constant")c("standardized","risk","two_parameter"))) {
         if(plan=="cross" && method=="raw") next
         st <- proc.time()[3]; key <- paste(family,kind,plan,method,sep="_")
         cf <- if(f$status=="ok") tryCatch(correct(y[i]-train$m[i],train$r[i],rep(1,length(i)),p,method),error=identity) else c(NA,NA)
         if(inherits(cf,"error")) add(key,NULL,f$time,conditionMessage(cf)) else
         add(key,f$test$m+cf[1]+cf[2]*f$test$r,f$time+proc.time()[3]-st,f$status,f$nodes,f$iter,f$attempts)
       }
     }
   }
 }
 result <- do.call(rbind,rows)
 Y <- do.call(rbind,curves)
 result$cross_prev <- NA_real_
 for(m in unique(result$method)) {
   j <- which(result$method==m)
   if(length(j)>1) result$cross_prev[j[-1]] <- rowMeans(Y[j[-1],,drop=FALSE]<Y[j[-length(j)],,drop=FALSE])
 }
 saveRDS(cbind(a[rep(1,nrow(result)),],result),paste0(path,".tmp"))
 stopifnot(file.rename(paste0(path,".tmp"),path))
 message(index," of ",nrow(cells))
 TRUE
}
tasks <- if(length(args)>=5)as.integer(args[5]) else seq_len(nrow(cells))
stopifnot(all(tasks %in% seq_len(nrow(cells))))
z <- parallel::mclapply(tasks,make,mc.cores=workers,mc.preschedule=FALSE,mc.set.seed=FALSE)
stopifnot(all(vapply(z,isTRUE,logical(1))))
