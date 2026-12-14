#' Specify positive relative observation scales
#'
#' The observation scale is sigma times r. Use fixed, externally prepared
#' designs (including any centering). A log design cannot contain an intercept.
#' The affine model uses one column and a uniform prior on bounds.
#' @param type One of constant, known, log or affine.
#' @param Z Numeric matrix of predictors.
#' @param offset Vector of positive relative scales for known scales.
#' @param mean,precision Gaussian prior mean and precision for log coefficients.
#' @param support Declared two endpoints of the affine predictor domain.
#' @param bounds Two increasing bounds for the affine slope.
#' @param nodes Number of quadrature nodes per shape branch and affine integral.
#' @details Set `options(exdqlm.scale_backend = "R")` to select the reference
#'   implementation. The default `"auto"` uses compiled kernels when present.
#'   The value `"cpp"` requires a compiled installation. The controller,
#'   hyperprior updates and random-number stream remain in R.
#' @param node_tol Optional positive tolerance for successive fits at doubled
#'   quadrature resolutions. Checks changes in fitted moments and the log
#'   standard deviations of the shape and affine factors. NULL uses a fixed
#'   grid. Adaptive fits require two resolved grids and also check changes
#'   in shape mean and fitted readout in posterior and response SD units,
#'   respectively. Inspect diagnostics$grid_warning even after numerical convergence.
#'   Fewer than two effective nodes trigger a warning flag. Passing this
#'   heuristic alone cannot certify integration accuracy.
#' @param max_nodes Upper bound per branch. With adaptation enabled,
#'   the fit must pass the refinement check to be marked converged.
#' @param extrapolate Permit log predictors outside the training range.
#' @return An observation scale specification for a static or dynamic fitter.
#' @examples
#' x <- seq(-1, 1, length.out = 20)
#' sm <- exal_scale("log", Z = cbind(x))
#' fit <- exalStaticLDVB(sin(x), cbind(1, x), .3, scale_model = sm,
#'                       max_iter = 100, verbose = FALSE)
#' exal_quantile(fit)
#' @export
exal_scale <- function(type = c("constant", "known", "log", "affine"),
                       Z = NULL, offset = NULL, mean = NULL, precision = NULL,
                       support = NULL, bounds = NULL, nodes = 48L, extrapolate = FALSE,
                       node_tol = NULL, max_nodes = 256L) {
  type <- match.arg(type)
  .scale_count(nodes, 8L)
  .scale_count(max_nodes, 8L)
  if (!is.null(node_tol) && (length(node_tol)!=1 || !is.numeric(node_tol) ||
      !is.finite(node_tol) || node_tol<=0 || max_nodes<=nodes))
    stop("Adaptive quadrature requires positive node_tol and max_nodes > nodes")
  if (!is.logical(extrapolate) || length(extrapolate)!=1 || is.na(extrapolate))
    stop("extrapolate must be TRUE or FALSE")
  if (type != "known" && !is.null(offset)) stop("offset requires type = known")
  if (type != "log" && (!is.null(mean) || !is.null(precision)))
    stop("Gaussian controls require a log link")
  if (type != "affine" && (!is.null(support) || !is.null(bounds)))
    stop("support and bounds require an affine link")
  if (type == "known") {
    .scale_positive(offset)
    if(!is.null(dim(offset))) stop("Known scale offsets must be a vector")
  }
  if (type %in% c("constant","known")) {
    if (!is.null(Z)) stop("Unexpected scale design")
  } else {
    if(is.null(Z)) stop("Supply the scale design Z")
    Z <- as.matrix(Z)
    p <- ncol(Z)
    if (!is.numeric(Z) || !p || any(!is.finite(Z)) || anyDuplicated(colnames(Z)) ||
        qr(cbind(1,Z))$rank != p+1L) stop("Use a finite full-rank scale design without an intercept")
    if (type == "log") {
      if (is.null(mean)) mean <- numeric(p)
      if (is.null(precision)) precision <- diag(p)
      if (length(mean)!=p || !is.numeric(mean) || any(!is.finite(mean)) ||
          !identical(dim(precision),c(p,p)) || !isSymmetric(precision) ||
          any(!is.finite(precision))) stop("Invalid Gaussian scale prior")
      chol(precision)
    } else {
      if (p != 1 || length(support)!=2 || length(bounds)!=2 ||
          any(!is.finite(c(support,bounds))) || diff(support)<=0 || diff(bounds)<=0 ||
          min(Z)<support[1] || max(Z)>support[2] || min(1+outer(support,bounds))<=1e-8)
        stop("Affine scales require one column, support and bounds ensuring strict positivity")
    }
  }
  structure(list(type=type, Z=Z, offset=offset, mean=mean, precision=precision,
                 support=support, bounds=bounds, nodes=nodes, extrapolate=extrapolate,
                 node_tol=node_tol, max_nodes=max_nodes, schema_version=1L),class="exalScale")
}

.scale_positive <- function(x) {
  if (!length(x) || !is.numeric(x) || any(!is.finite(x)) || any(x<=0))
    stop("Relative scales must be finite and positive")
  invisible(x)
}

.scale_count <- function(x, low = 1L) {
  if (length(x)!=1L || !is.numeric(x) || !is.finite(x) || x<low || x!=floor(x))
    stop("Expected integer count >= ",low)
}

.scale_setup <- function(sm,n) {
  if (is.null(sm)) sm <- exal_scale()
  if (!inherits(sm,"exalScale")) stop("Use exal_scale()")
  if ((!is.null(sm$Z) && nrow(sm$Z)!=n) ||
      (sm$type=="known" && length(sm$offset)!=n)) stop("Scale row count does not match y")
  sm
}

.scale_new <- function(sm, future, n) {
  if (is.null(sm) || sm$type=="constant") {
    if (!is.null(future)) stop("Unexpected future_scale for constant scale")
    return(rep(1,n))
  }
  if (is.null(future)) stop("Supply future_scale for a varying observation scale")
  if (sm$type=="known") {
    .scale_positive(future)
    if(length(future)!=n) stop("Wrong future_scale length")
    return(as.numeric(future))
  }
  Z <- as.matrix(future)
  if (!is.numeric(Z) || nrow(Z)!=n || ncol(Z)!=ncol(sm$Z) || any(!is.finite(Z)) ||
      !identical(colnames(sm$Z),colnames(Z))) stop("Invalid future_scale columns, names or rows")
  if(sm$type=="affine") {
    if(min(Z)<sm$support[1] || max(Z)>sm$support[2]) stop("Outside affine support")
  } else if (!sm$extrapolate && (any(apply(Z,2,min)<apply(sm$Z,2,min)) ||
                                  any(apply(Z,2,max)>apply(sm$Z,2,max)))) {
    stop("Outside training range. Set extrapolate = TRUE at fit time to permit this")
  }
  Z
}

.scale_draw <- function(sm,Z,index) {
  if (is.null(sm) || sm$type %in% c("constant","known")) return(Z)
  u <- drop(Z %*% sm$draws[index,])
  r <- if(sm$type=="log") exp(u) else 1+u
  .scale_positive(r)
  r
}

.scale_mean <- function(sm,Z) {
  if (is.null(sm) || sm$type %in% c("constant","known")) return(Z)
  if (!is.null(sm$q)) {
    a <- drop(Z %*% sm$q$m)
    r <- if(sm$type=="log") exp(a+rowSums((Z%*%sm$q$V)*Z)/2) else 1+a
  } else {
    r <- numeric(nrow(Z))
    for (i in seq_len(nrow(sm$draws))) r <- r+.scale_draw(sm,Z,i)/nrow(sm$draws)
  }
  .scale_positive(r)
  r
}
