# Rscript cpp_benchmark.R destination [quick|standard|extended]
# Compare complete fits under the same initial values, data and serial seeds.
suppressPackageStartupMessages(library(exdqlm))
args <- commandArgs(TRUE)
dest <- if(length(args)) args[1L] else "cpp"
mode <- if(length(args)>1L) args[2L] else "standard"
stopifnot(mode %in% c("quick","standard","extended"))
dir.create(dest,recursive=TRUE,showWarnings=FALSE)
R <- switch(mode,quick=1L,standard=3L,extended=7L)
Ns <- switch(mode,quick=40L,standard=120L,extended=c(120L,500L,2000L))
jobs <- c("log_vb","affine_vb","log_al_vb","log_mc","log_weighted_mc")
# Any NA in the raw C++ routine is a request for centered R integration.
grid <- expand.grid(k=-c(.8,2,3,25.7,63,99.4,127,128,181,201,751,3200,10000),
                    x=10^c(-3,-1,0,2,4,8), y=10^c(-12,-3,-1,2,4))
grid$r <- with(grid,mapply(exdqlm:::.exal_gig_log_integral,k,x,y))
grid$cpp <- with(grid,mapply(exdqlm:::.scale_logI_cpp,k,x,y))
grid$fallback <- with(grid,is.na(mapply(exdqlm:::cpp_scale_logI,k,x,y)))
grid$error <- with(grid,abs(cpp-r)/(1+abs(r)))
write.csv(grid,file.path(dest,"log_normalizers.csv"),row.names=FALSE)
print(c(max_error=max(grid$error),fallback_count=sum(grid$fallback)))
stopifnot(max(grid$error)<1e-10)
timings <- list()
for(n in Ns) {
  set.seed(41)
  x <- seq(-1,1,length.out=n)
  X <- cbind(1,x)
  y <- x+rnorm(n)*exp(.4*x)
  for(job in jobs) {
    spec <- if(job=="affine_vb") exal_scale("affine",Z=cbind(x),support=c(-1,1),
                                             bounds=c(-.8,.8),nodes=48) else
      exal_scale("log",Z=cbind(x),nodes=48)
    vb <- grepl("vb$",job)
    fit <- function(backend,random_seed) {
      old <- options(exdqlm.scale_backend=backend)
      on.exit(options(old))
      set.seed(random_seed)
      if(vb) exalStaticLDVB(y,X,.3,scale_model=spec,al.ind=job=="log_al_vb",
                            n.samp=4,verbose=FALSE,max_iter=300) else
        exalStaticMCMC(y,X,.3,scale_model=spec,
                       case_weights=if(job=="log_weighted_mc") seq(.2,1.8,length.out=n),
                       n.burn=25,n.mcmc=100,slice.width=.4,verbose=FALSE)
    }
    for(i in seq_len(R)) {
      res <- list()
      for(backend in if(i%%2L) c("R","cpp") else c("cpp","R")) {
        gc()
        t <- system.time(a <- fit(backend,71+i),gcFirst=FALSE)
        stopifnot(all(is.finite(a$samp.beta)),all(is.finite(a$samp.sigma)))
        res[[backend]] <- if(vb) c(a$qbeta$m,a$qbeta$V,a$observation_scale$q$m,
                      a$qsiggam$sigma_mean,a$qsiggam$gamma_mean) else
          c(colMeans(a$samp.beta),colMeans(a$observation_scale$draws),
            mean(a$samp.sigma),mean(a$samp.gamma))
        timings[[length(timings)+1L]] <- data.frame(n,job,backend,rep=i,
          cpu_s=unname(sum(t[1:2])),elapsed_s=unname(t[3]),
          object_bytes=as.numeric(object.size(a)),iterations=if(vb) a$iter else 125,
          converged=if(vb) a$converged else NA)
      }
      for(j in (length(timings)-1L):length(timings))
        timings[[j]]$max_abs_diff <- max(abs(res$R-res$cpp))
    }
    write.csv(do.call(rbind,timings),file.path(dest,"times.csv"),row.names=FALSE)
  }
}
z <- do.call(rbind,timings)
a <- aggregate(cbind(cpu_s,elapsed_s,object_bytes)~n+job+backend,z,median)
m <- merge(subset(a,backend=="R"),subset(a,backend=="cpp"),by=c("n","job"),suffixes=c("_R","_cpp"))
m$cpu_ratio <- with(m,cpu_s_R/cpu_s_cpp)
m$time_ratio <- with(m,elapsed_s_R/elapsed_s_cpp)
write.csv(m,file.path(dest,"summary.csv"),row.names=FALSE)
print(m)
print(sessionInfo())
