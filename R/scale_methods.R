#' Predict a static quantile regression
#'
#' @param object A fitted static model.
#' @inheritParams exal_quantile
#' @param ... Reserved. Unknown arguments are rejected.
#' @return A vector of fitted signal means or predictive quantiles.
#' @export
predict.exalStaticFit <- function(object, newdata = NULL, future_scale = NULL,
                                  target = c("signal", "predictive"),
                                  level = object$p0, ...) {
  if (length(list(...))) stop("Unknown static prediction arguments")
  exal_quantile(object, newdata, future_scale, match.arg(target), level)
}

#' Summarize observation scales on a fitted or future design
#'
#' These are scales of the working distribution. They need not equal
#' conditional standard deviations. Posterior draws (variational draws
#' for LDVB) determine all summaries. Coefficients apply to the relative
#' scale, on its specified link. The fitted baseline is multiplied into
#' the scale draw by draw, preserving dependence in MCMC.
#' @param fit A static or dynamic fit made with [exal_scale()].
#' @param future_scale Optional positive offset vector or new design matrix.
#' @param level Pointwise probability for equal-tailed intervals.
#' @param rows Optional distinct row indices into the supplied or training design.
#' @param return.draws Include row by sample scales.
#' @return A list of coefficient, relative and absolute scale summaries.
#'   Each summary gives a mean and two endpoints. Optional draws of the
#'   absolute scale have design rows first. For large designs use rows to
#'   work in chunks.
#' @export
exal_scale_summary <- function(fit, future_scale = NULL, level = .95,
                               rows = NULL, return.draws = FALSE) {
  sm <- fit$observation_scale
  if (!inherits(sm, "exalScale")) stop("Fit with scale_model = exal_scale(...)")
  if (!is.numeric(level) || length(level)!=1 || !is.finite(level) ||
      level<=0 || level>=1) stop("Invalid interval probability")
  if (!is.logical(return.draws) || length(return.draws)!=1 || is.na(return.draws))
    stop("return.draws must be TRUE or FALSE")
  n <- length(fit$y)
  if (is.null(future_scale)) {
    future_scale <- if (sm$type=="known") sm$offset else sm$Z
  } else n <- NROW(future_scale)
  z <- .scale_new(sm, future_scale, n)
  if (is.null(rows)) rows <- seq_len(n)
  if (!is.numeric(rows) || !length(rows) || any(!is.finite(rows)) ||
      any(rows!=floor(rows) | rows<1 | rows>n) || anyDuplicated(rows))
    stop("Invalid design rows")
  z <- if (is.matrix(z)) z[rows,,drop=FALSE] else z[rows]
  sigma <- as.numeric(fit$samp.sigma)
  .scale_positive(sigma)
  if (!is.null(sm$draws) && nrow(sm$draws)!=length(sigma)) stop("Misaligned draws")
  summarize <- function(x) {
    limits <- matrix(apply(x,1L,stats::quantile,probs=c(1-level,1+level)/2,
                           names=FALSE),2L)
    data.frame(mean=rowMeans(x),lower=limits[1,],upper=limits[2,])
  }
  coef <- NULL
  if (!is.null(sm$draws)) {
    coef <- summarize(t(sm$draws))
    if (!is.null(colnames(sm$Z))) rownames(coef) <- colnames(sm$Z)
  }
  r <- matrix(vapply(seq_along(sigma), function(i) .scale_draw(sm,z,i),
                     numeric(length(rows))),length(rows))
  total <- sweep(r,2L,sigma,"*")
  .scale_positive(total)
  list(type=sm$type, level=level, rows=rows, coefficients=coef, relative=summarize(r),
       scale=summarize(total), draws=if (return.draws) total)
}

#' Plot pointwise quantile estimator intervals
#' @param x An [exal_uncertainty()] result.
#' @param index Optional abscissas in evaluation order.
#' @param ... Additional graphics parameters passed to plot.
#' @return Invisibly the supplied object.
#' @export
plot.exalUncertainty <- function(x, index = seq_len(nrow(x$summary)), ...) {
  z <- x$summary
  if (!is.numeric(index) || any(!is.finite(index)) || length(index)!=nrow(z))
    stop("One numeric index per estimate required")
  args <- utils::modifyList(list(x=index, y=z$point, xlab="Evaluation index",
    ylab=x$target, main=paste(100*x$level,"% pointwise",x$interval,"intervals"),
    ylim=range(z$point,z$lower,z$upper), pch=19),list(...))
  do.call(graphics::plot,args)
  graphics::segments(index,z$lower,index,z$upper,col="#186479")
  invisible(x)
}
