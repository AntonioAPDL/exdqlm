.scale_static_inputs <- function(fit,X=NULL,future_scale=NULL) {
  if (!inherits(fit,"exalStaticFit") && !inherits(fit,c("exalStaticLDVB","exalStaticMCMC")))
    stop("Expected a static fit. Use issued forecast records for dynamic calibration")
  train <- is.null(X)
  if(train) X <- fit$X
  if(is.null(X)) stop("Supply the location design")
  X <- as.matrix(X)
  b <- if(!is.null(fit$qbeta$m)) as.numeric(fit$qbeta$m) else colMeans(as.matrix(fit$samp.beta))
  if(!is.numeric(X) || any(!is.finite(X)) || !nrow(X) || ncol(X)!=length(b) ||
     (!is.null(colnames(fit$X)) && !identical(colnames(X),colnames(fit$X))))
    stop("Location design columns must match the fitted design")
  sm <- fit$observation_scale
  if(train && is.null(future_scale))
    future_scale <- if(!is.null(sm$offset)) sm$offset else sm$Z
  Z <- .scale_new(sm,future_scale,nrow(X))
  list(X=X,Z=Z,b=b,m=drop(X%*%b),r=.scale_mean(sm,Z))
}

#' Static working or predictive quantiles
#'
#' @param fit Static MCMC or LDVB fit.
#' @param newdata Location design, with the original columns, or NULL for training data.
#' @param future_scale Matching known scales or matrix of scale covariates.
#' @param target The working signal mean or a quantile of the predictive mixture.
#' @param level Probability for predictive inversion. Signal uses the fitted level.
#' @return A numeric vector, one value per design row.
#' @export
exal_quantile <- function(fit,newdata=NULL,future_scale=NULL,
                          target=c("signal","predictive"),level=fit$p0) {
  d <- .scale_static_inputs(fit,newdata,future_scale)
  if(match.arg(target)=="signal") {
    if(!isTRUE(all.equal(level,fit$p0))) stop("The signal uses the fitted level")
    return(d$m)
  }
  if(length(level)!=1 || !is.finite(level) || level<=0 || level>=1) stop("Invalid level")
  b <- as.matrix(fit$samp.beta); s <- as.numeric(fit$samp.sigma)
  g <- if(isTRUE(fit$dqlm.ind)) rep(0,length(s)) else as.numeric(fit$samp.gamma)
  if(!length(s) || length(s)!=nrow(b) || length(s)!=length(g)) stop("Aligned draws required")
  # Invert the average conditional CDF, preserving parameter alignment.
  vapply(seq_len(nrow(d$X)),function(i) {
    mu <- drop(b%*%d$X[i,])
    Z <- if(is.matrix(d$Z)) d$Z[i,,drop=FALSE] else d$Z[i]
    t <- s*vapply(seq_along(s),function(j) .scale_draw(fit$observation_scale,Z,j),numeric(1))
    obj <- function(q) mean(vapply(seq_along(s),function(j)
      pexal(q,fit$p0,mu[j],t[j],g[j]),numeric(1)))-level
    stats::uniroot(obj,range(mu)+c(-1,1)*max(t),extendInt="upX",tol=1e-8)$root
  },numeric(1))
}

.scale_correction <- function(e,r,w,tau,method) {
  .scale_positive(r)
  if(length(e)!=length(r) || length(e)!=length(w) || any(!is.finite(e)) ||
     any(!is.finite(w)) || any(w<0) || sum(w)<=0) stop("Invalid calibration sample")
  switch(method,raw=c(0,0),global=c(.scale_wq(e,w,tau),0),
         standardized=c(0,.scale_wq(e/r,w,tau)),
         risk=c(0,.scale_wq(e/r,w*r,tau)),
         two_parameter={
           j <- w>0
           gap <- diff(sort(unique(r[j])))
           if(!length(gap)) stop("Two-parameter shift requires varying scale")
           # An optimal vertex slope lies between the pairwise extreme slopes.
           lim <- diff(range(e[j]))/min(gap)
           obj <- function(b) {
             u <- e-b*r
             u <- u-.scale_wq(u,w,tau)
             sum(w*u*(tau-(u<0)))
           }
           b <- if(lim==0) 0 else stats::optimize(obj,c(-lim,lim),tol=1e-9)$minimum
           c(.scale_wq(e-b*r,w,tau),b)
         })
}

.scale_record <- function(x,as_of) {
  required <- c("origin","horizon","target_time","available_time","training_end",
                "level","raw_q","spread","y")
  if(!all(required%in%names(x)) || !nrow(x)) stop("Incomplete forecast record")
  if(!is.numeric(as_of) || length(as_of)!=1 || !is.finite(as_of)) stop("Supply one as_of cutoff")
  if(!all(vapply(x[required],is.numeric,logical(1))) ||
     any(!is.finite(as.matrix(x[setdiff(required,"y")]))) ||
     any(x$training_end>x$origin | x$target_time<=x$origin |
         x$available_time<x$target_time | x$level<=0 | x$level>=1 |
         x$horizon<=0 | x$target_time-x$origin!=x$horizon))
    stop("Inconsistent issue, target, level or availability")
  .scale_positive(x$spread)
  if(!"series"%in%names(x)) x$series <- "1"
  if(!"method_id"%in%names(x)) x$method_id <- "1"
  key <- c("series","method_id","level","origin","horizon")
  if(anyNA(x[key]) || anyDuplicated(x[key])) stop("Invalid or duplicate forecast key")
  x <- x[x$available_time<=as_of & is.finite(x$y),,drop=FALSE]
  if(!nrow(x)) stop("No available calibration outcomes")
  x
}

.scale_groups <- function(x) {
  # Length-prefix strings so embedded separators cannot merge two cells.
  encode <- function(z) paste0(nchar(as.character(z)),"#",z)
  factor(paste(encode(x$series),encode(x$method_id),x$horizon,sprintf("%.17g",x$level)))
}

.scale_shifts <- function(x,w,method) {
  vapply(split(seq_len(nrow(x)),.scale_groups(x)),function(j) {
    .scale_correction(x$y[j]-x$raw_q[j],x$spread[j],w[j],x$level[j[1]],method)
  },numeric(2))
}

#' Calibrate a quantile on static data or issued forecasts
#'
#' @param object Static fit or data frame of issued forecasts with numeric
#'   origin, training_end, horizon, target_time, available_time, level, y,
#'   raw_q and positive spread. Optional series and method_id columns.
#' @param method Identity, constant, standardized, original-loss proportional
#'   or joint intercept and scale correction.
#' @param y,X,scale_data Optional calibration responses, location and scale
#'   designs. Supply both y and X for an independent calibration split.
#' @param split Use independent weights for held-out calibration observations.
#' @param as_of Last numeric calendar index available for calibration.
#' @param lead_ends Optional strictly increasing integer upper endpoints of
#'   pooled forecast leads, e.g. c(1,7,30). Default fits separate leads.
#' @param regime_mass Optional positive common-cell pseudo-count. Supply
#'   a regime column known at each origin. Unseen regimes use the common
#'   shift. Mixture weights precede any risk weighting. Only for forecasts.
#' @return A separate calibration object. Shifts are a constant and a
#'   scale multiplier. The original draws remain unchanged.
#' @export
exal_calibrate <- function(object,method=c("raw","global","standardized","risk","two_parameter"),
                           y=NULL,X=NULL,scale_data=NULL,split=FALSE,as_of=NULL,
                           lead_ends=NULL,regime_mass=NULL) {
  pooled <- !is.null(lead_ends) || !is.null(regime_mass)
  if(pooled && !is.data.frame(object)) stop("Pooling requires forecast records")
  if(!is.null(lead_ends) && (!is.numeric(lead_ends) || !length(lead_ends) ||
     any(!is.finite(lead_ends)) || any(lead_ends<1 | lead_ends!=floor(lead_ends)) ||
     is.unsorted(lead_ends,strictly=TRUE))) stop("Invalid lead endpoints")
  if(!is.null(regime_mass) && (!is.numeric(regime_mass) || length(regime_mass)!=1 ||
     !is.finite(regime_mass) || regime_mass<=0)) stop("Invalid regime mass")
  method <- match.arg(method)
  if(is.data.frame(object)) {
    x <- .scale_record(object,as_of)
    cells <- .scale_cells(x,lead_ends)
    shift <- if(pooled) .scale_pooled(x,cells,method,regime_mass,rep(1,nrow(x))) else
      .scale_shifts(x,rep(1,nrow(x)),method)
    out <- list(records=x,as_of=as_of,method=method,shift=shift,
                count=table(cells),target="forecast",
                lead_ends=lead_ends,regime_mass=regime_mass,
                tail_count=tapply(pmin(x$level,1-x$level),cells,sum))
  } else {
    if(split && (is.null(y) || is.null(X))) stop("Supply independent calibration y and X")
    if(is.null(y)) y <- object$y
    if(is.null(y)) stop("Provide calibration responses")
    d <- .scale_static_inputs(object,X,scale_data)
    if(!split && ((!is.null(object$y) && !identical(as.numeric(y),as.numeric(object$y))) ||
       (!is.null(object$X) && !isTRUE(all.equal(d$X,object$X,check.attributes=FALSE)))))
      stop("Calibration differs from training data. Use split = TRUE")
    if(!split && !is.null(scale_data)) {
      trained <- .scale_static_inputs(object)
      if(!isTRUE(all.equal(d$Z,trained$Z))) stop("Scale differs from training. Use split = TRUE")
    }
    w <- if(split || is.null(object$case_weights)) rep(1,length(y)) else object$case_weights
    if(length(y)!=length(d$m)) stop("Calibration length mismatch")
    shift <- .scale_correction(as.numeric(y)-d$m,d$r,w,object$p0,method)
    out <- list(fit=object,method=method,shift=shift,split=split,
                calibration=list(y=as.numeric(y),X=d$X,scale_data=scale_data),
                target="static",count=length(y),tail_ess=min(object$p0,1-object$p0)*sum(w)^2/sum(w^2))
  }
  structure(out,class="exalCalibration")
}

#' Predict a calibrated quantile
#' @param object Output from [exal_calibrate()].
#' @param newdata Static location design or future issued records.
#' @param future_scale Scale design or positive offsets for new static observations.
#' @param monotone Apply isotonic regression within each forecast group.
#' @param ... Reserved for extensions.
#' @return A data frame of raw, shift and corrected values.
#' @export
predict.exalCalibration <- function(object,newdata=NULL,future_scale=NULL,monotone=FALSE,...) {
  if(object$target=="static") {
    d <- .scale_static_inputs(object$fit,newdata,future_scale)
    raw <- d$m
    shift <- object$shift[1]+d$r*object$shift[2]
  } else {
    x <- newdata
    if(!is.data.frame(x) || !all(c("origin","level","horizon","raw_q","spread")%in%names(x)) ||
       any(x$origin<object$as_of)) stop("Supply later forecast records")
    if(!"series"%in%names(x)) x$series <- "1"
    if(!"method_id"%in%names(x)) x$method_id <- "1"
    .scale_positive(x$spread)
    fields <- c("origin","horizon","level","raw_q","spread")
    if(!nrow(x) || !all(vapply(x[fields],is.numeric,logical(1))) ||
       any(!is.finite(as.matrix(x[fields]))) || any(x$level<=0 | x$level>=1 | x$horizon<=0) ||
       anyNA(x[c("series","method_id")])) stop("Invalid issued forecast")
    cell <- as.character(.scale_cells(x,object$lead_ends))
    if(!is.null(object$lead_ends) || !is.null(object$regime_mass)) {
      key <- paste0(nchar(cell),"#",cell)
      cell <- paste0(key,"*")
      if(!is.null(object$regime_mass)) {
        local <- paste0(key,":",.scale_regime(x))
        use <- local %in% colnames(object$shift)
        cell[use] <- local[use]
      }
    }
    j <- match(cell,colnames(object$shift))
    if(anyNA(j)) stop("Missing calibration group")
    raw <- x$raw_q
    shift <- object$shift[1,j]+x$spread*object$shift[2,j]
  }
  corrected <- raw+shift
  if(monotone && object$target=="forecast") {
    group <- x
    group$level <- group$origin
    for(j in split(seq_along(raw),.scale_groups(group))) {
      k <- j[order(x$level[j])]
      if(anyDuplicated(x$level[k])) stop("Duplicate forecast level")
      if(length(k)>1) corrected[k] <- stats::isoreg(x$level[k],corrected[k])$yf
    }
  }
  data.frame(raw=raw,shift=shift,corrected=corrected,row.names=NULL)
}

#' @export
print.exalCalibration <- function(x,...) {
  cat("Quantile calibration (",x$target,", ",x$method,")\n",sep="")
  print(x$shift)
  invisible(x)
}

#' Generate prefix-only forecast records
#'
#' @param y Response vector indexed by consecutive calendar periods.
#' @param origins,horizons Distinct positive integer indices and leads.
#' @param issue Function of prefix, origin, horizons and level returning a
#'   data frame with raw_q and spread in horizon order. Refit preprocessing
#'   within the callback and avoid closures over future data.
#' @param level One fitted probability.
#' @param reporting_lag Nonnegative integer delay until an outcome is known.
#' @return Issued records for retrospective calibration. Unobserved targets
#'   have missing outcomes.
#' @export
exal_rolling <- function(y,origins,horizons,issue,level,reporting_lag=0L) {
  .scale_count(reporting_lag,0)
  for(z in list(origins,horizons))
    if(!length(z) || !is.numeric(z) || any(!is.finite(z)) || any(z<1 | z!=floor(z)) ||
       anyDuplicated(z)) stop("Invalid origins or horizons")
  if(!is.numeric(y) || !is.null(dim(y)) || any(is.infinite(y)) ||
     max(origins)>length(y) || min(origins)<=reporting_lag ||
     length(level)!=1 || !is.finite(level) || level<=0 || level>=1)
    stop("Invalid series, level or reporting lag")
  do.call(rbind,lapply(origins,function(i) {
    prefix <- y[seq_len(i)]
    end <- i-reporting_lag
    prefix[seq_along(prefix)>end] <- NA_real_
    z <- issue(prefix,i,horizons,level)
    if(!is.data.frame(z) || nrow(z)!=length(horizons) ||
       !is.numeric(z$raw_q) || any(!is.finite(z$raw_q)) || !is.numeric(z$spread))
      stop("Expected raw_q and spread for each horizon")
    if("horizon" %in% names(z) && !isTRUE(all(z$horizon==horizons)))
      stop("Returned horizons are out of order")
    .scale_positive(z$spread)
    t <- i+horizons
    data.frame(origin=i,training_end=end,horizon=horizons,target_time=t,
               available_time=t+reporting_lag,level=level,raw_q=z$raw_q,
               spread=z$spread,y=y[t])
  }))
}

#' @export
summary.exalCalibration <- function(object,...) {
  object[intersect(c("target","method","shift","count","tail_ess","tail_count","lead_ends","regime_mass","as_of","split"), names(object))]
}

#' Evaluate issued forecasts after a frozen calibration
#'
#' @param object Forecast calibration from [exal_calibrate()].
#' @param records Issued evaluation records, with the same schema.
#' @param as_of Last available outcome index for evaluation.
#' @param monotone Apply isotonic projection before evaluating the corrected values.
#' @return One row per eligible forecast with paired losses and hit indicators.
#'   Aggregate on the same keys across methods. Rows can be dependent.
#' @export
exal_score <- function(object,records,as_of,monotone=FALSE) {
  if(!inherits(object,"exalCalibration") || object$target!="forecast")
    stop("Expected a forecast calibration")
  # Project the full issued set before filtering unavailable outcomes.
  pred <- predict.exalCalibration(object,records,monotone=monotone)
  records$corrected <- pred$corrected
  x <- .scale_record(records,as_of)
  e <- x$y-x$raw_q
  d <- x$y-x$corrected
  x$raw_loss <- e*(x$level-(e<0))
  x$corrected_loss <- d*(x$level-(d<0))
  x$raw_hit <- e<=0
  x$corrected_hit <- d<=0
  x
}

# Use a temporary copy for pooling. Original horizons remain available for
# scoring, ordering, release checks and calendar blocks.
.scale_cells <- function(x, ends=NULL) {
  if (!is.null(ends)) {
    h <- x$horizon
    if (any(h != floor(h) | h < 1 | h > max(ends)))
      stop("Horizon outside declared lead blocks")
    x$horizon <- findInterval(h, ends, left.open=TRUE)+1L
  }
  .scale_groups(x)
}

.scale_regime <- function(x) {
  g <- x[["regime"]]
  if (is.null(g) || !is.atomic(g) || !is.null(dim(g)) || anyNA(g) ||
      any(!nzchar(as.character(g)))) stop("Supply a known regime at issue time")
  as.character(g)
}

.scale_pooled <- function(x, cells, method, strength, w) {
  groups <- split(seq_len(nrow(x)),cells)
  g <- if (!is.null(strength)) .scale_regime(x)
  values <- lapply(groups,function(j) {
    eval_shift <- function(mass)
      .scale_correction(x$y[j]-x$raw_q[j],x$spread[j],mass,x$level[j[1]],method)
    result <- matrix(eval_shift(w[j]),2L,dimnames=list(NULL,"*"))
    if (is.null(strength)) return(result)
    labels <- sort(unique(g[j]),method="radix")
    part <- vapply(labels,function(label) {
      # Normalize to cell size so a common rescaling of masses cancels.
      eval_shift(w[j]*(length(j)*(g[j]==label)+strength))
    },numeric(2))
    colnames(part) <- paste0(":",labels)
    cbind(result,part)
  })
  key <- unlist(Map(function(id,m) paste0(nchar(id),"#",id,colnames(m)),
                    names(values),values),use.names=FALSE)
  result <- do.call(cbind,unname(values))
  colnames(result) <- key
  result
}

#' Extract issued quantiles from equally weighted predictive paths
#'
#' @param paths Finite numeric matrix. Rows index complete simulated paths,
#'   columns index leads. Supply response draws, not conditional quantiles.
#' @param levels Distinct probabilities strictly between zero and one.
#' @param horizons Positive integer lead labels in column order.
#' @param floor_spread Positive lower bound for the predictive IQR.
#' @return A data frame in level-major order with lower empirical quantiles
#'   and a floored predictive interquartile range. Add calendar fields before
#'   calibration. Pool paths only when equal weighting is appropriate.
#' @examples
#' exal_path_quantiles(matrix(1:12,6,2),c(.25,.75))
#' @export
exal_path_quantiles <- function(paths,levels,horizons=seq_len(ncol(paths)),
                                floor_spread=1e-8) {
  if (!is.matrix(paths) || !is.numeric(paths) || nrow(paths)<2 || !ncol(paths) ||
      any(!is.finite(paths))) stop("Need finite predictive paths by lead")
  if (!is.numeric(levels) || !length(levels) || any(!is.finite(levels)) ||
      any(levels<=0 | levels>=1) || anyDuplicated(levels)) stop("Invalid levels")
  if (!is.numeric(horizons) || length(horizons)!=ncol(paths) ||
      any(!is.finite(horizons)) || any(horizons<1 | horizons!=floor(horizons)) ||
      anyDuplicated(horizons)) stop("Invalid horizons")
  if (!is.numeric(floor_spread) || length(floor_spread)!=1 ||
      !is.finite(floor_spread) || floor_spread<=0) stop("Invalid spread floor")
  n <- length(levels)
  q <- vapply(seq_len(ncol(paths)),function(j)
    stats::quantile(paths[,j],c(levels,.25,.75),type=1,names=FALSE),numeric(n+2))
  spread <- pmax(floor_spread,q[n+2,]-q[n+1,])
  .scale_positive(spread)
  data.frame(horizon=rep(horizons,n),level=rep(levels,each=ncol(paths)),
             raw_q=as.vector(t(q[seq_len(n),,drop=FALSE])),spread=rep(spread,n))
}
