.scale_seed <- function(seed) {
  if(is.null(seed)) return(function() invisible(NULL))
  old <- get0(".Random.seed",envir=.GlobalEnv,inherits=FALSE)
  set.seed(seed)
  function() {
    if(is.null(old)) {
      if(exists(".Random.seed",envir=.GlobalEnv,inherits=FALSE)) rm(".Random.seed",envir=.GlobalEnv)
    } else assign(".Random.seed",old,envir=.GlobalEnv)
  }
}

.scale_interval <- function(draws,point,level,interval) {
  if(any(!is.finite(draws)) || !length(point) || length(point)!=ncol(draws))
    stop("Non-finite or misaligned bootstrap results")
  probs <- c(1-level,1+level)/2
  lim <- matrix(apply(draws,2,stats::quantile,probs=probs,type=7,names=FALSE),2)
  if(interval=="basic") lim <- 2*rep(point,each=2)-lim[2:1,,drop=FALSE]
  data.frame(point=as.numeric(point),lower=lim[1,],upper=lim[2,],row.names=NULL)
}

.scale_random_mass <- function(B,n) {
  x <- matrix(stats::rexp(B*n),B,n)
  n*x/rowSums(x)
}

.scale_refit <- function(fit,w,refit) {
  if(!is.null(refit)) {
    b <- refit(w)
    if(length(b$y)!=length(w) || !isTRUE(all.equal(as.numeric(b$y),as.numeric(fit$y))) ||
       !isTRUE(all.equal(as.numeric(b$case_weights),as.numeric(w))))
      stop("Refit must retain response order and apply the supplied masses")
    if(!inherits(b,class(fit)[1]) || !isTRUE(all.equal(fit$p0,b$p0)) ||
       !identical(fit$dqlm.ind,b$dqlm.ind) || !identical(fit$beta_prior$type,b$beta_prior$type))
      stop("Refit changed the engine, prior or level")
  } else {
    args <- fit$scale_refit
    if(is.null(args)) stop("Legacy fit needs an explicit refit(weights) function or fit with scale_model = exal_scale()")
    args$W <- w
    b <- do.call(.scale_fit,args)
  }
  if(identical(b$converged,FALSE)) stop("Variational refit did not converge")
  b
}

#' Paired refit or calendar-block uncertainty for a quantile estimator
#'
#' Refit once per weight vector and keep one estimate per replicate.
#' The calendar method conditions on the issued forecasts. It describes
#' recalibration uncertainty, not inference on a latent state.
#' @param object A static fit or [exal_calibrate()] result.
#' @param B Number of replicates.
#' @param newdata,future_scale Prediction inputs as in [exal_quantile()].
#' @param level Interval probability.
#' @param interval Percentile or basic endpoints.
#' @param seed Local integer seed.
#' @param refit Optional function of one vector of likelihood masses, returning
#'   a refitted static model. Required for legacy fits and learned preprocessing.
#' @param block_length Positive calendar block width for forecast records.
#' @param weights Optional positive B by n matrix for shared paired weights.
#' @param monotone Enforce monotonicity for each future forecast replicate.
#' @return An exalUncertainty object with pointwise intervals, outer estimates,
#'   shifts and resampling metadata. No general coverage guarantee applies.
#' @export
exal_uncertainty <- function(object,B=399L,newdata=NULL,future_scale=NULL,
                             level=.95,interval=c("percentile","basic"),seed=NULL,
                             refit=NULL,block_length=NULL,weights=NULL,monotone=FALSE) {
  interval <- match.arg(interval)
  .scale_count(B,2)
  if(length(level)!=1 || !is.finite(level) || level<=0 || level>=1) stop("Invalid level")
  restore <- .scale_seed(seed)
  on.exit(restore())
  if(!inherits(object,"exalCalibration")) object <- exal_calibrate(object)
  calendar <- object$target=="forecast"
  block_ess <- NULL
  shifts <- matrix(NA_real_,B,length(object$shift))
  split_w <- NULL
  if(calendar) {
    .scale_count(block_length)
    if(!is.null(weights) || !is.null(refit)) stop("Calendar records require shared block draws")
    x <- object$records
    block <- (x$origin-min(x$origin))%/%block_length
    j <- match(block,sort(unique(block)))
    if(length(unique(j))<2) stop("Need at least two nonempty blocks")
    if(any(vapply(split(j,.scale_groups(x)),function(k) length(unique(k))<2,logical(1))))
      stop("Need at least two occupied blocks per cell")
    weights <- .scale_random_mass(B,max(j))[,j,drop=FALSE]
    weights <- nrow(x)*weights/rowSums(weights)
    block_ess <- vapply(split(seq_len(nrow(x)),.scale_groups(x)),function(k) {
      mass <- rowsum(t(weights[,k,drop=FALSE]),j[k])
      colSums(mass)^2/colSums(mass^2)
    },numeric(B))
    point <- if(is.null(newdata)) as.numeric(object$shift) else
      predict.exalCalibration(object,newdata,monotone=monotone)$corrected
    target <- if(is.null(newdata)) "shift coefficients conditional on forecast records" else
      "corrected quantile conditional on forecast records"
    if(object$method=="raw") stop("Identity has no shift uncertainty")
  } else {
    if(!is.null(block_length)) stop("Unordered paired refits are static only")
    a <- object$fit
    if(identical(a$converged,FALSE)) stop("Base fit did not converge")
    if(any(a$case_weights!=1)) stop("Paired bootstrap requires a unit-mass training sample")
    N <- length(a$y)
    if(!N) stop("Training rows required for paired inference")
    if(is.null(weights)) weights <- .scale_random_mass(B,N)
    if(!is.matrix(weights) || !all(dim(weights)==c(B,N)) || any(!is.finite(weights)) ||
       any(weights<=0)) stop("Expected positive B by n weights")
    weights <- N*weights/rowSums(weights)
    if(object$split) split_w <- .scale_random_mass(B,object$count)
    point <- predict.exalCalibration(object,newdata,future_scale)$corrected
    target <- "static quantile estimator"
  }
  draws <- matrix(NA_real_,B,length(point))
  for(i in seq_len(B)) {
    tryCatch({
      tmp <- object
      if(calendar) {
        tmp$shift <- .scale_shifts(x,weights[i,],object$method)
        draws[i,] <- if(is.null(newdata)) as.numeric(tmp$shift) else
          predict.exalCalibration(tmp,newdata,monotone=monotone)$corrected
      } else {
        tmp$fit <- .scale_refit(a,weights[i,],refit)
        if(tmp$split) {
          ca <- tmp$calibration
          d <- .scale_static_inputs(tmp$fit,ca$X,ca$scale_data)
          tmp$shift <- .scale_correction(ca$y-d$m,d$r,split_w[i,],a$p0,tmp$method)
        } else {
          d <- .scale_static_inputs(tmp$fit)
          tmp$shift <- .scale_correction(as.numeric(tmp$fit$y)-d$m,d$r,weights[i,],a$p0,tmp$method)
        }
        draws[i,] <- predict.exalCalibration(tmp,newdata,future_scale)$corrected
      }
      shifts[i,] <- as.numeric(tmp$shift)
    },error=function(e) stop("Replicate ",i," failed: ",conditionMessage(e),call.=FALSE))
  }
  structure(list(target=target,method=object$method,level=level,interval=interval,
                 summary=.scale_interval(draws,point,level,interval),draws=draws,
                 shifts=shifts,weights=weights,split_weights=split_w,seed=seed,
                 block_length=block_length,groups=if(calendar) colnames(object$shift),
                 blocks=if(calendar) block,block_ess=block_ess,successful=B,attempted=B),
            class="exalUncertainty")
}

#' Model-based repeated-trajectory intervals
#'
#' The supplied procedure must generate an entire path, refit the same rule
#' and evaluate the true-law quantile at the simulated history. The interval
#' targets repeated-path error at a random terminal history.
#' @param fit Original fitted trajectory model.
#' @param simulate_path Function of fit returning a simulated history.
#' @param refit Function of simulated history returning a fresh fit.
#' @param forecast Function of a fit returning its forecast quantile vector.
#' @param oracle Function of generating fit and simulated history, in that order.
#' @param B,level,seed Replicate count, interval probability and local seed.
#' @return Forecasts, simulated error roots and reversed-root intervals.
#' @export
exal_trajectory <- function(fit,simulate_path,refit,forecast,oracle,B=399L,level=.95,seed=NULL) {
  .scale_count(B,2)
  if(!is.finite(level) || level<=0 || level>=1) stop("Invalid level")
  restore <- .scale_seed(seed)
  on.exit(restore())
  point <- forecast(fit)
  roots <- matrix(NA_real_,B,length(point))
  for(i in seq_len(B)) {
    path <- simulate_path(fit)
    a <- forecast(refit(path)); b <- oracle(fit,path)
    if(length(a)!=length(point) || length(b)!=length(point)) stop("Mismatched forecast horizon")
    roots[i,] <- a-b
  }
  lim <- .scale_interval(roots,rep(0,length(point)),level,"basic")
  list(point=point,roots=roots,lower=point+lim$lower,upper=point+lim$upper,
       target="repeated-path forecast quantile",level=level)
}

#' @export
print.exalUncertainty <- function(x,...) {
  cat(x$target,"\n",x$successful," replicates, ",100*x$level,"% ",x$interval," intervals\n",sep="")
  print(x$summary)
  invisible(x)
}

#' @export
summary.exalUncertainty <- function(object,...) {
  object[c("target","method","level","interval","summary","successful","attempted")]
}
