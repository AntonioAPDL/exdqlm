# Usage: Rscript scripts/development/v09blocks.R OUTPUT 1000 399
library(exdqlm)
args <- commandArgs(TRUE)
dest <- args[1]
dir.create(dest,recursive=TRUE,showWarnings=FALSE)
M <- as.integer(args[2]); B <- as.integer(args[3])
stopifnot(M>=2,B>=2)
here <- dirname(normalizePath(sub("^--file=","",grep("^--file=",commandArgs(),value=TRUE)[1])))
Rcpp::sourceCpp(file.path(here,"v09blocks.cpp"))
tau <- .3; ph <- .7; bias <- .4
H <- c(1,3,5,10,20); widths <- c(1,3,5,10,20,40)
j <- 4:243; N <- length(j)
cases <- expand.grid(lead=H,scenario=c("stationary","seasonal","delayed","break"),stringsAsFactors=FALSE)
n <- max(j)+max(H); K <- nrow(cases)
# Innovation schedule. The benchmark issued quantiles know the seasonal
# schedule and delay. They ignore the intercept and volatility break.
make <- function(s) {
 t <- seq_len(n)
 br <- s=="break" & t>123
 list(lag=if(s=="delayed") 2 else 0,mu=.35*br,
   std=if(s=="seasonal") exp(.45*sin(t*2*pi/12)) else rep(1,n),infl=1+.5*br)
}
schedules <- lapply(cases$scenario,make)
ix <- lapply(seq_len(K),function(k) {
 f <- schedules[[k]]; h <- cases$lead[k]; a <- j-f$lag; d <- h+f$lag
 J <- outer(a,seq_len(d),"+")
 vec <- function(x) drop(matrix(x[J],N)%*%(ph^((d-1):0)))
 raw <- qnorm(tau)*sqrt(drop(matrix(f$std[J]^2,N)%*%(ph^(2*((d-1):0)))))+bias
 mean <- vec(f$mu)-raw
 sd <- sqrt(drop(matrix((f$std[J]*f$infl[J])^2,N)%*%(ph^(2*((d-1):0)))))
 target <- uniroot(function(q) mean(pnorm(q,mean,sd))-tau,c(-10,10),tol=1e-13)$root
 list(a=a,d=d,raw=raw,target=target,end=mean[N]+qnorm(tau)*sd[N])
})
avg_target <- vapply(ix,"[[",numeric(1),"target")
last_target <- vapply(ix,"[[",numeric(1),"end")
stopifnot(max(abs(avg_target[cases$scenario!="break"]+bias))<1e-10)
one <- function(i) {
 set.seed(907000+i); z <- rnorm(n)
 e <- vapply(seq_len(K),function(k){
   f <- schedules[[k]]
   y <- as.numeric(filter(f$mu+f$std*f$infl*z,ph,method="recursive"))
   x <- ix[[k]]
   y[j+cases$lead[k]]-ph^x$d*y[x$a]-x$raw
 },numeric(N))
 point <- apply(e,2,quantile,probs=tau,type=1,names=FALSE)
 do.call(rbind,lapply(widths,function(L) {
   seed <- 2709000+i
   set.seed(seed)
   b <- v09block(e,L,B,tau)
   if(i==1) {
     records <- do.call(rbind,lapply(seq_len(K),function(k) {
      h <- cases$lead[k]; d <- schedules[[k]]$lag
      data.frame(origin=j,training_end=j-d,horizon=h,target_time=j+h,level=tau,
           available_time=j+h+d,spread=1,y=e[,k],raw_q=0,method_id=cases$scenario[k])
     }))
     f <- exal_calibrate(records,"global",as_of=n+2)
     u <- exal_uncertainty(f,B=B,block_length=L,seed=seed)
     g <- getFromNamespace(".scale_groups","exdqlm")(f$records)
     x <- match(as.character(g[seq(1,nrow(records),N)]),colnames(f$shift))
     stopifnot(max(abs(u$draws[,2*x-1]-b$draws))<1e-11,
               max(abs(f$shift[1,x]-point))<1e-11,
               max(abs(u$block_ess-b$ess))<1e-10)
   }
   lim <- apply(b$draws,2,quantile,probs=c(.025,.975),type=7,names=FALSE)
   cover <- function(q) lim[1,]<=q & q<=lim[2,]
   data.frame(id=i,cases,L=L,point,avg_target,last_target,low=lim[1,],high=lim[2,],
    cover_avg=cover(avg_target),cover_last=cover(last_target),
    width=lim[2,]-lim[1,],nblock=N/L,ess=median(b$ess))
 }))
}
vals <- vector("list",M)
for(i in seq_len(M)) {
 vals[[i]] <- one(i)
 if(i%%100==0 || i==1) {cat("Validated",i,"histories\n");flush.console()}
}
z <- do.call(rbind,vals)
a <- aggregate(cbind(cover_avg,cover_last,width,nblock,ess)~scenario+lead+L,z,mean)
a$n <- M; a$se <- sqrt(a$cover_avg*(1-a$cover_avg)/M)
a$last_se <- sqrt(a$cover_last*(1-a$cover_last)/M)
write.csv(z,gzfile(file.path(dest,"calendar_raw.csv.gz")),row.names=FALSE)
write.csv(a,file.path(dest,"calendar.csv"),row.names=FALSE)
print(subset(a,lead==5 & scenario=="stationary"))
