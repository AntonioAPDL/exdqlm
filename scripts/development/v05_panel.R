# Rscript scripts/development/v05_panel.R NEW_OUTPUT_FOLDER
# Four matched priors or approximations and explicit cap sensitivity.
library(exdqlm)
dest <- commandArgs(TRUE)[1]
dir.create(dest,showWarnings=FALSE,recursive=TRUE)
get_internal <- function(name) getFromNamespace(name,"exdqlm")
plan <- expand.grid(scenario=1:3,start=c(1,.05),prior=c("ridge","gaussian","rhs_ns","laplace_delta"),
                    stringsAsFactors=FALSE)
plan <- subset(plan,prior!="ridge" | start==1)
plan$cap <- 40
plan <- rbind(plan,data.frame(scenario=1,start=1,prior="laplace_delta",cap=c(20,30)),
  data.frame(scenario=4:6,start=1,prior="laplace_delta",cap=40))
plan$id <- seq_len(nrow(plan))
write.csv(plan,file.path(dest,"plan.csv"),row.names=FALSE)
one <- function(i) {
  prior <- plan$prior[i]; cap <- plan$cap[i]; j <- plan$scenario[i]
  n <- c(200,80,30,200,200,200)[j]; p <- c(10,12,36,10,10,10)[j]
  rho <- c(0,.65,.8,0,0,0)[j]; amplitude <- if(j==2) .2 else 1
  seed <- if(j %in% c(1,4,5,6)) 71801 else 94520+j
  al <- !(j %in% c(4,6)); hetero <- j %in% c(2,5,6)
  set.seed(seed)
  R <- chol(rho^abs(outer(2:p,2:p,"-")))
  sample_X <- function(N) cbind(1,matrix(rnorm(N*(p-1)),N)%*%R)
  X <- sample_X(n); testX <- sample_X(1000)
  b <- c(1,amplitude*c(2,-1.5),rep(0,p-3))
  z <- seq(-1,1,length.out=n)
  y <- drop(X%*%b)+exp(hetero*.5*z)*rnorm(n)
  sm <- if(hetero) exal_scale("log",Z=cbind(z),nodes=32) else exal_scale(nodes=32)
  ctrl <- if(prior!="ridge") list(tau0=.25,init_tau=plan$start[i],warn_on_collapse=FALSE,
    eta_bounds=list(lambda=c(-cap,cap),tau=c(-cap,cap)))
  if(prior=="gaussian") ctrl$rhs_vb <- "gaussian"
  a <- list(y=y,X=X,p0=.5,al.ind=al,scale_model=sm,
    beta_prior=if(prior %in% c("gaussian","laplace_delta")) "rhs" else prior,
    beta_prior_controls=ctrl,verbose=FALSE,n.samp=4)
  if(prior=="ridge") a$V0 <- diag(c(1e6,rep(4,p-1)))
  # Use the public fitter to normalize controls, then wrap only the sparse
  # update to record state summaries. The initial three sweeps are discarded.
  res <- data.frame(plan[i,],seed,n,p,rho,amplitude,al,hetero,iter=NA,stopped=FALSE,
    scale_boundary=FALSE,collapse=FALSE,grid_warning=FALSE,tau=NA,signal2=NA,
    signal3=NA,noise_rms=NA,test_rmse=NA,objective="",error="")
  tryCatch({
    cfg <- do.call(exalStaticLDVB,c(a,list(max_iter=3)))$scale_refit
    cfg$maxit <- if(j==3) 400L else 1000L
    log <- new.env(parent=emptyenv())
    log$data <- list()
    step <- cfg$pr$update_vb
    cfg$pr$update_vb <- function(st,q) {
      s <- step(st,q)
      if(prior=="ridge") return(s)
      idx <- 2:p
      mode_grad <- variational_grad <- NA_real_
      if (prior=="rhs_ns") {
        lambda <- s$lambda[idx];tau <- s$tau; slab <- s$c2
      } else {
        u <- s$eta_lambda_hat[idx]; t <- s$eta_tau_hat; l <- s$eta_c_hat
        lambda <- exp(u); tau <- exp(t); slab <- exp(l)
        B <- (q$m^2+diag(q$V))[idx]
        if (prior=="gaussian") {
          pr <- get_internal(".static_rhs_gaussian_params")(s,cfg$pr$controls)
          v <- get_internal(".static_rhs_gaussian_eval")(pr$m,pr$S,B,cfg$pr$controls)
          variational_grad <- max(abs(v$dm))
        } else {
          w <- plogis(l-2*(t+u))
          beta_grad <- -w+B*exp(-2*(u+t))
          g <- c(beta_grad+1-2*plogis(2*u),sum(beta_grad)+1-2*plogis(2*(t-log(.25))),
                 sum(w-1+B/slab)/2-2+2/slab)
          mode_grad <- max(abs(g))
        }
      }
      prec <- cfg$pr$beta_system_vb(s)$prec_diag[idx]
      log$data[[s$iter]] <- c(iter=s$iter,tau=tau,slab=slab,
        kappa_qbeta=kappa(q$V,exact=TRUE),mode_gradient=mode_grad,
        gaussian_mean_gradient=variational_grad,lambda=lambda,product=tau*lambda,
        prior_precision=prec,beta=q$m,beta_var=diag(q$V))
      s
    }
    fit <- do.call(get_internal(".scale_fit"),cfg)
    res$objective <- fit$diagnostics$objective
    res$stopped <- fit$converged
    res$iter <- fit$iter
    smry <- fit$beta_prior$summary
    res$scale_boundary <- isTRUE(smry$scale_boundary)
    res$collapse <- isTRUE(smry$collapse_flag)
    res$grid_warning <- fit$diagnostics$grid_warning
    tr <- data.frame(iter=seq_len(fit$iter),objective=fit$diagnostics$elbo)
    if(prior!="ridge") {
      res$tau <- smry$tau
      tr <- cbind(tr,as.data.frame(do.call(rbind,log$data))[,-1])
    }
    write.csv(tr,file.path(dest,sprintf("trace%02d.csv",i)),row.names=FALSE)
    bh <- fit$qbeta$m
    res$signal2 <- bh[2]; res$signal3 <- bh[3]
    res$noise_rms <- sqrt(mean(bh[4:p]^2))
    res$test_rmse <- sqrt(mean((testX%*%(bh-b))^2))
    res
  },error=function(e) {res$error <- conditionMessage(e);res})
}
runs <- list()
for(i in seq_len(nrow(plan))) {
  runs[[i]] <- one(i)
  print(runs[[i]])
  write.csv(do.call(rbind,runs),file.path(dest,"results.csv"),row.names=FALSE)
}
allfits <- do.call(rbind,runs)
reference <- subset(allfits,scenario %in% c(1,4,5,6) & cap==40 & start==1 & prior=="laplace_delta")
stopifnot(nrow(reference)==4,all(reference$scale_boundary),!any(reference$stopped),
          !any(nzchar(allfits$error)))
