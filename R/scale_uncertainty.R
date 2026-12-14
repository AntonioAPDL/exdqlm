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
  if(any(!is.finite(draws)) || any(!is.finite(point)) || !length(point) || length(point)!=ncol(draws))
    stop("Non-finite or misaligned bootstrap results")
  probs <- c(1-level,1+level)/2
  lim <- matrix(apply(draws,2,stats::quantile,probs=probs,type=7,names=FALSE),2)
  if(interval=="basic") lim <- 2*rep(point,each=2)-lim[2:1,,drop=FALSE]
  data.frame(point=as.numeric(point),lower=lim[1,],upper=lim[2,],row.names=NULL)
}

.scale_random_mass <- function(B,n) {
  x <- matrix(stats::rexp(B*n),B,n)
  .scale_normalize(x,B,n)
}

# Normalize on the row scale so large, finite supplied masses cannot overflow.
.scale_normalize <- function(w, B, n) {
  if(!is.matrix(w) || !is.numeric(w) || !all(dim(w)==c(B,n)) ||
     any(!is.finite(w)) || any(w<=0)) stop("Expected positive B by n weights")
  w <- w/apply(w, 1L, max)
  w <- n*w/rowSums(w)
  if(any(w<=0)) stop("Mass ratio exceeds numerical range")
  w
}

# Use the same directory for staging and committing each completed replicate.
# An interrupted write never becomes a completed checkpoint.
.scale_save <- function(x, path) {
  tmp <- tempfile("replicate-", tmpdir=dirname(path))
  on.exit(unlink(tmp))
  saveRDS(x, tmp)
  if(!file.rename(tmp,path)) stop("Cannot commit bootstrap checkpoint")
}

.scale_checkpoint <- function(path, inputs) {
  if(!is.character(path) || length(path)!=1L || is.na(path) || !nzchar(path))
    stop("Expected a checkpoint directory")
  if(!dir.exists(path) && !dir.create(path, recursive=TRUE))
    stop("Cannot create bootstrap checkpoint directory")
  tmp <- tempfile("signature-")
  on.exit(unlink(tmp))
  # Normalize closure environments across saveRDS/readRDS before hashing.
  # The first serialization can differ from a restored fit even when both
  # carry identical recipe values and code.
  stable <- unserialize(serialize(inputs,NULL,version=2))
  saveRDS(stable,tmp,version=2,compress=FALSE)
  key <- unname(tools::md5sum(tmp))
  if(is.na(key)) stop("Cannot verify checkpoint inputs")
  manifest <- file.path(path, "exal-uncertainty.rds")
  if(file.exists(manifest)) {
    if(!identical(readRDS(manifest),key))
      stop("Checkpoint inputs differ. Use the original inputs or a new directory")
  } else {
    if(length(list.files(path))) stop("Choose an empty checkpoint directory")
    .scale_save(key,manifest)
  }
  key
}

.scale_check_uq_fit <- function(fit, label) {
  if (identical(fit$converged,FALSE)) stop(label, " did not converge")
  if (isTRUE(fit$diagnostics$grid_warning)) stop(label, " has unresolved quadrature")
  if (isTRUE(fit$diagnostics$scale_stalled)) stop(label, " has a stalled scale update")
  if (isTRUE(fit$beta_prior$summary$collapse_flag) ||
      isTRUE(fit$beta_prior$summary$scale_boundary) ||
      isTRUE(fit$beta_prior$summary$stalled)) stop(label, " has unresolved shrinkage")
  invisible(TRUE)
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
    # Static variational location and scale summaries are analytic moments.
    # Retain the smallest legal draw count for internal refits only.
    if(identical(args$engine,"LDVB")) args$n <- 1L
    args$W <- w
    b <- do.call(.scale_fit,args)
  }
  .scale_check_uq_fit(b, "Variational refit")
  b
}

# For fixed issued records only the masses vary. Sort once per calibration
# cell. A two-parameter fit still needs its complete convex profile.
.scale_block_shifter <- function(x,method) {
  if(!method %in% c("global","standardized","risk"))
    return(function(w) .scale_shifts(x,w,method))
  groups <- split(seq_len(nrow(x)),.scale_groups(x))
  cells <- lapply(groups,function(j) {
    e <- x$y[j]-x$raw_q[j]
    if(method!="global") e <- e/x$spread[j]
    if(any(!is.finite(e))) stop("Non-finite residual")
    list(j=j, order=order(e), e=e, tau=x$level[j[1L]])
  })
  function(w) vapply(cells,function(cell) {
    mass <- w[cell$j]
    if(method=="risk") mass <- mass*x$spread[cell$j]
    if(!is.finite(sum(mass)) || sum(mass)<=0) stop("Invalid calibration masses")
    hit <- which(cumsum(mass[cell$order])>=cell$tau*sum(mass))[1L]
    c0 <- cell$e[cell$order[hit]]
    if(method=="global") c(c0,0) else c(0,c0)
  },numeric(2))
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
#' @param workers Number of Unix fork workers for independent outer replicates.
#'   Use one (the default) in graphical sessions, on Windows, or when linked
#'   numeric libraries are unsafe to fork. Set BLAS and OpenMP threads to one
#'   before starting R when forking.
#' @param checkpoint Optional private directory for completed replicates.
#'   Supply a seed and reuse the same saved fit, package build, RNG settings
#'   and inputs to resume. Use a new directory after changing code or external
#'   dependencies. Do not share one directory across concurrent calls.
#'   Custom refit callbacks are ineligible because their state is not verified.
#' @param split_weights Optional positive B by calibration-size matrix for
#'   held-out data. It should be generated independently of the fitting masses.
#' @details Masses and replicate-specific seeds are generated in the parent.
#'   With a seed, scheduling and resume order leave the estimates unchanged.
#'   Unresolved grid and shrinkage flags block paired inference.
#'   Any failed replicate stops inference. The exalRefitError condition records
#'   its index, seed and masses. Re-run with the same checkpoint to recompute
#'   missing entries. The mean_mcse field describes simulation error of the
#'   outer mean, assuming independent replicates. It does not assess endpoints
#'   or quantify mixing of inner MCMC chains.
#' @return An exalUncertainty object with pointwise intervals, outer estimates,
#'   shifts and resampling metadata. No general coverage guarantee applies.
#' @export
exal_uncertainty <- function(object,B=399L,newdata=NULL,future_scale=NULL,
                             level=.95,interval=c("percentile","basic"),seed=NULL,
                             refit=NULL,block_length=NULL,weights=NULL,monotone=FALSE,
                             workers=1L,checkpoint=NULL,split_weights=NULL) {
  interval <- match.arg(interval)
  .scale_count(B,2)
  .scale_count(workers)
  if(workers>1 && .Platform$OS.type=="windows")
    stop("Use workers = 1 on Windows")
  if(!is.null(checkpoint) && (is.null(seed) || !is.null(refit)))
    stop("Checkpointing requires a seed and the built-in refit")
  if(!is.null(refit) && !is.function(refit)) stop("Expected a refit function")
  if(!is.logical(monotone) || length(monotone)!=1L || is.na(monotone))
    stop("monotone must be TRUE or FALSE")
  if(length(level)!=1 || !is.finite(level) || level<=0 || level>=1) stop("Invalid level")
  restore <- .scale_seed(seed)
  on.exit(restore())
  if(!inherits(object,"exalCalibration")) object <- exal_calibrate(object)
  calendar <- object$target=="forecast"
  if(!is.null(split_weights) && !isTRUE(object$split))
    stop("split_weights requires a separate calibration split")
  if(!calendar && monotone) stop("Monotone projection requires forecast records")
  block_ess <- NULL
  split_w <- NULL
  if(calendar) {
    .scale_count(block_length)
    if(!is.null(weights) || !is.null(refit)) stop("Calendar records require shared block draws")
    x <- object$records
    cells <- .scale_cells(x,object$lead_ends)
    shifter <- if(is.null(object$lead_ends) && is.null(object$regime_mass))
      .scale_block_shifter(x,object$method) else
      function(w) .scale_pooled(x,cells,object$method,object$regime_mass,w)
    block <- (x$origin-min(x$origin))%/%block_length
    j <- match(block,sort(unique(block)))
    if(length(unique(j))<2) stop("Need at least two nonempty blocks")
    if(any(vapply(split(j,cells),function(k) length(unique(k))<2,logical(1))))
      stop("Need at least two occupied blocks per cell")
    weights <- .scale_random_mass(B,max(j))[,j,drop=FALSE]
    weights <- nrow(x)*weights/rowSums(weights)
    block_ess <- vapply(split(seq_len(nrow(x)),cells),function(k) {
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
    .scale_check_uq_fit(a, "Base fit")
    if(any(a$case_weights!=1)) stop("Paired bootstrap requires a unit-mass training sample")
    N <- length(a$y)
    if(!N) stop("Training rows required for paired inference")
    if(is.null(refit) && is.null(a$scale_refit))
      stop("Legacy fit needs an explicit refit(weights) function or fit with scale_model = exal_scale()")
    weights <- if(is.null(weights)) .scale_random_mass(B,N) else .scale_normalize(weights,B,N)
    if(object$split) split_w <- if(is.null(split_weights)) .scale_random_mass(B,object$count) else
      .scale_normalize(split_weights,B,object$count)
    point <- predict.exalCalibration(object,newdata,future_scale)$corrected
    target <- "static quantile estimator"
  }
  # Seed a local RNG for every refit. Never rely on scheduling or a
  # fork-inherited stream. The parent consumes the same RNG in both modes.
  seeds <- sample.int(.Machine$integer.max,B,replace=FALSE)
  key <- NULL
  if(!is.null(checkpoint)) {
    key <- .scale_checkpoint(checkpoint, list(schema=2L, object=object,
      newdata=newdata, future_scale=future_scale, monotone=monotone, weights=weights,
      split=split_w, seeds=seeds, block_length=block_length, rng=RNGkind(),
      backend=getOption("exdqlm.scale_backend","auto"), r=R.version.string))
  }
  one <- function(i) {
    if(!calendar) {
      undo <- .scale_seed(seeds[i])
      on.exit(undo())
    }
    tryCatch({
      if(!is.null(key)) {
        file <- file.path(checkpoint,sprintf("rep-%09d.rds",i))
        if(file.exists(file)) {
          z <- readRDS(file)
          if(!identical(z$key,key) || !identical(z$id,i) || !identical(z$seed,seeds[i]) ||
             length(z$draw)!=length(point) || length(z$shift)!=length(object$shift) ||
             any(!is.finite(c(z$draw,z$shift)))) stop("Invalid saved replicate")
          return(z)
        }
      }
      tmp <- object
      if(calendar) {
        tmp$shift <- shifter(weights[i,])
        value <- if(is.null(newdata)) as.numeric(tmp$shift) else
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
        value <- predict.exalCalibration(tmp,newdata,future_scale)$corrected
      }
      if(length(value)!=length(point) || length(tmp$shift)!=length(object$shift) ||
         any(!is.finite(c(value,tmp$shift)))) stop("Non-finite or misaligned estimator")
      z <- list(id=i, key=key, seed=seeds[i], draw=as.numeric(value), shift=as.numeric(tmp$shift))
      if(!is.null(key)) .scale_save(z,file)
      z
    }, error=function(e) list(failure=conditionMessage(e)))
  }
  ids <- seq_len(B)
  values <- if(workers>1)
    parallel::mclapply(ids,one,mc.cores=min(workers,B),mc.set.seed=FALSE)
  draws <- matrix(NA_real_,B,length(point))
  shifts <- matrix(NA_real_,B,length(object$shift))
  for(i in ids) {
    z <- if(workers==1) one(i) else values[[i]]
    if(!is.list(z) || !identical(z$id,i)) {
      msg <- if(is.list(z) && !is.null(z$failure)) z$failure else "worker did not return a result"
      stop(structure(list(message=paste0("Replicate ",i," failed: ",msg), call=NULL,
                          index=i, seed=seeds[i], weights=weights[i,],
                          split_weights=if(!is.null(split_w)) split_w[i,]),
                     class=c("exalRefitError","error","condition")))
    }
    draws[i,] <- z$draw
    shifts[i,] <- z$shift
  }
  structure(list(target=target,method=object$method,level=level,interval=interval,
                 summary=.scale_interval(draws,point,level,interval),draws=draws,
                 shifts=shifts,weights=weights,split_weights=split_w,seed=seed,
                 replicate_seeds=seeds,mean_mcse=apply(draws,2L,stats::sd)/sqrt(B),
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
  if(length(level)!=1 || !is.finite(level) || level<=0 || level>=1) stop("Invalid level")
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
