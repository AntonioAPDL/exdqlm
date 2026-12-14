# Rscript competition.R OUTPUT NREP WORKERS [start] [nodes] [R|cpp|auto] [mode] [original CSV for repair]
# Each (scenario, level, replicate) uses fresh independent training and test noise.
# The noise law is standardized to unit variance before introducing scale variation.
library(exdqlm)
stopifnot(requireNamespace("quantreg",quietly=TRUE))
args <- commandArgs(TRUE)
dir.create(args[1],recursive=TRUE,showWarnings=FALSE)
nr <- as.integer(args[2]); workers <- as.integer(args[3])
first <- if(length(args)>=4) as.integer(args[4]) else 1L
K <- if(length(args)>=5) as.integer(args[5]) else 48L
backend <- if(length(args)>=6) args[6] else "R"
sim <- length(args)>=7 && args[7]=="mcmc"
split_run <- length(args)>=7 && args[7]=="split"
mode <- if(length(args)>=7) args[7] else "regular"
stopifnot(mode%in%c("regular","split","mcmc","controls","flat","repair"))
flat <- mode=="flat"
repair <- mode=="repair"
if(repair) {
  original <- read.csv(args[8])
  targets <- subset(original,flagged & endsWith(method,"_raw"))
  stopifnot(nrow(targets)>0,all(targets$nodes==K),all(targets$backend==backend))
}
options(exdqlm.scale_backend=backend)
laws <- c("normal_flat","normal_affine","normal_log","AL_log","exAL_log",
          "t4_log","skew_switch","lognormal","normal_nonlinear")
levels <- c(.1,.5,.9)
tasks <- expand.grid(law=laws,p=levels,rep=first:(first+nr-1L),stringsAsFactors=FALSE)
if(flat) tasks <- subset(tasks,!law%in%c("normal_flat","normal_affine","normal_nonlinear"))
if(repair) tasks <- unique(targets[c("law","p","rep")])
n <- 160L
toy <- function(law,p) {
  x <- seq(-1,1,length.out=n)
  s <- switch(law,normal_flat=rep(1,n),normal_affine=1+.5*x,exp(.5*x))
  if(flat) s <- rep(1,n)
  q <- 1+2*x
  if (law=="normal_affine" || law=="normal_flat" || law=="normal_nonlinear")
    q <- q+s*qnorm(p)
  if(law %in% c("AL_log","exAL_log")) {
    # Independent convolution. Reflect a moderate shape for the upper tail.
    g <- if(law=="AL_log") 0 else if(p<=.5) .7 else -.7
    a <- (g<0)+(p-(g<0))/(2*pnorm(-abs(g))*exp(g*g/2))
    h <- g/(if(g<0) a else 1-a)
    noise <- function(m) {
      (rexp(m,a)-rexp(m,1-a)+h*abs(rnorm(m)))/
        sqrt(1/a^2+1/(1-a)^2+h*h*(1-2/pi))
    }
  } else if(law=="t4_log") {
    noise <- function(m) (rt(m,4)-qt(p,4))/sqrt(2)
  } else if(law %in% c("skew_switch","lognormal")) {
    sign <- if(law=="skew_switch") ifelse(x>0,-1,1) else rep(1,n)
    noise <- function(m) sign*(exp(.75*rnorm(m))-exp(.75*qnorm(ifelse(sign==1,p,1-p))))/
        sqrt(expm1(.75^2)*exp(.75^2))
  } else noise <- function(m) rnorm(m)-qnorm(p)
  list(x=x,q=q,s=s,y=q+s*noise(n),test=matrix(s*noise(n*150),n))
}
one <- function(i) {
  a <- tasks[i,]; law <- a$law; p <- a$p
  id <- a$rep*100L+match(law,laws)+10L*match(p,levels)
  path <- file.path(args[1],paste0(mode,"-",id,".rds"))
  if(file.exists(path)) {
    saved <- readRDS(path)
    stopifnot(all(saved$nodes==K | ((flat || repair) & saved$nodes>K)),all(saved$backend==backend),all(saved$sim==sim))
    return(saved)
  }
  set.seed(34100L+id)
  d <- toy(law,p); x <- d$x; y <- d$y; X <- cbind(1,x)
  # Feasible two-stage QR and location-scale Gaussian competitors.
  rq <- function(w) drop(X%*%quantreg::rq.fit.br(w*X,w*y,tau=p)$coefficients)
  loc <- lm.fit(X,y)$fitted.values
  # Profile Gaussian likelihood over a log-scale slope.
  profile <- function(b) {
    w <- exp(-b*x)
    m <- drop(X%*%lm.fit(w*X,w*y)$coefficients)
    list(m=m,s=sqrt(mean(((y-m)*w)^2))/w)
  }
  ga <- profile(optimize(function(b) sum(log(profile(b)$s)),c(-3,3))$minimum)
  pred <- list(QR=rq(rep(1,n)),feasibleQR=rq(1/ga$s),Gaussian=ga$m+ga$s*qnorm(p),
               pooledGaussian=loc+sqrt(mean((y-loc)^2))*qnorm(p))
  if(mode%in%c("controls","flat")) {
    # Use the same estimated log dispersion for QR as for its feasible weighted counterpart.
    # A constant scale has just one distinct constant correction.
    correct <- getFromNamespace(".scale_correction","exdqlm")
    for(nm in names(pred)) {
      r <- if(nm=="pooledGaussian") rep(1,n) else ga$s
      for(m in c("global",if(nm!="pooledGaussian") c("standardized","risk","two_parameter"))) {
        coef <- correct(y-pred[[nm]],r,rep(1,n),p,m)
        pred[[paste(nm,m,sep="_")]] <- pred[[nm]]+coef[1]+coef[2]*r
      }
    }
  }
  info <- flags <- grid <- list()
  if(repair) {
    selected <- targets$method[targets$law==law & targets$p==p & targets$rep==a$rep]
    pred <- list()
  }
  if(split_run) {
    # Every fourth design point, with endpoints retained for training.
    hold <- seq(2,n,by=4)
    pred <- list(QR=pred$QR,feasibleQR=pred$feasibleQR,Gaussian=pred$Gaussian)
  }
  variants <- c("constant","log",if(law=="normal_affine") c("affine","oracle"))
  if(split_run) variants <- "log"
  if(length(args)>=7 && args[7]=="controls") variants <- character()
  for(type in variants) for(al in c(TRUE,FALSE)) {
    family <- if(al) "AL" else "exAL"
    name <- paste(family,type,sep="_")
    if(repair && !paste0(name,"_raw")%in%selected) next
    sm <- switch(type,constant=exal_scale(nodes=K),log=exal_scale("log",Z=cbind(x),nodes=K),
      affine=exal_scale("affine",Z=cbind(x),bounds=c(-.95,.95),support=c(-1,1),nodes=K),
      oracle=exal_scale("known",offset=d$s,nodes=K))
    if(split_run) {
      z <- cbind(x)
      train <- setdiff(seq_len(n),hold)
      v <- exalStaticLDVB(y[train],X[train,],p,al.ind=al,
                   scale_model=exal_scale("log",Z=z[train,,drop=FALSE],nodes=K),
                   n.samp=2,max_iter=2500,verbose=FALSE,tol=1e-5)
      stopifnot(v$converged,identical(v$diagnostics$backend,backend))
      for (m in c("raw","global","standardized","risk","two_parameter")) {
        obj <- exal_calibrate(v,m,y[hold],X[hold,],z[hold,,drop=FALSE],split=TRUE)
        pred[[paste(name,"split",m,sep="_")]] <- predict(obj,X,z)$corrected
      }
    }
    if(repair) {
      sm$node_tol <- .001
      sm$max_nodes <- 768
    }
    fit <- function(it) exalStaticLDVB(y,X,p,al.ind=al,scale_model=sm,n.samp=2,
                          max_iter=it,verbose=FALSE,tol=1e-5)
    f <- if(!sim) fit(500L) else exalStaticMCMC(y,X,p,al.ind=al,scale_model=sm,
                          n.burn=400,n.mcmc=800,slice.width=.4,verbose=FALSE)
    if(!sim && !f$converged) f <- fit(2500L)
    if(flat && isTRUE(f$diagnostics$grid_warning)) {
      sm$node_tol <- .001
      sm$max_nodes <- 768
      f <- fit(2500L)
    }
    if(backend != "auto") stopifnot(identical(f$diagnostics$backend,backend))
    if(!sim && !f$converged) stop("Failed convergence ",id," ",name)
    for(m in c("raw","global",if(type!="constant") c("standardized","risk","two_parameter"))) {
      key <- paste(name,m,sep="_")
      pred[[key]] <- predict(exal_calibrate(f,m))$corrected
      info[[key]] <- if(sim) 800 else f$iter
      grid[[key]] <- if(sim) K else f$diagnostics$nodes
      flags[[key]] <- isTRUE(f$diagnostics$grid_warning)
    }
  }
  loss <- function(e) e*(p-(e<0))
  baseline <- loss(d$test)
  result <- do.call(rbind,lapply(names(pred),function(method) {
    e <- pred[[method]]-d$q
    resid <- d$test-e
    hit <- rowMeans(resid<=0)
    data.frame(law,p,rep=a$rep,method,excess=mean(loss(resid)-baseline),oracle_score=mean(baseline),
      mse=mean(e^2),bias=mean(e),hit=mean(hit),hit_left=mean(hit[x<0]),hit_right=mean(hit[x>0]),
      flagged=isTRUE(flags[[method]]),iter=if(is.null(info[[method]])) NA else info[[method]],nodes=if(is.null(grid[[method]])) K else grid[[method]],backend,sim)
  }))
  stopifnot(all(is.finite(result$excess)))
  saveRDS(result,paste0(path,".part"))
  stopifnot(file.rename(paste0(path,".part"),path))
  result
}
z <- parallel::mclapply(seq_len(nrow(tasks)),one,mc.cores=workers,mc.set.seed=FALSE)
stopifnot(all(vapply(z,is.data.frame,logical(1))))
ans <- do.call(rbind,z)
if(repair) {
  keys <- c("law","p","rep","method")
  overlap <- merge(ans,original[original$flagged,],by=keys)
  stopifnot(!anyDuplicated(ans[keys]),nrow(overlap)==sum(original$flagged),
            nrow(overlap)==nrow(ans),max(abs(overlap$oracle_score.x-overlap$oracle_score.y))<1e-12)
  write.csv(ans,file.path(args[1],"replacements.csv"),row.names=FALSE)
  ans <- rbind(original[!original$flagged,],ans)
}
if(flat || repair) stopifnot(!any(ans$flagged))
write.csv(ans,file.path(args[1],"results.csv"),row.names=FALSE)
