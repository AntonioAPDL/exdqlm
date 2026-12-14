#' Transfer Function exDQLM - LDVB algorithm
#'
#' The function applies a Laplace-Delta Variational Bayes (LDVB) algorithm to
#' estimate the posterior of an exDQLM with an exponential-decay transfer
#' function component. For multivariate transfer inputs, each column of
#' \code{X} has its own instantaneous coefficient state in \eqn{\psi_t}, while a
#' single scalar decay rate \code{lam} controls persistence of the accumulated
#' transfer effect \eqn{\zeta_t}.
#'
#' @inheritParams exdqlmLDVB
#' @param X A numeric vector or matrix of transfer-function inputs. Vectors are
#'   treated as a univariate input series. Matrices should have one row per time
#'   point and one column per covariate.
#' @param lam Single transfer-function decay-rate parameter \eqn{\lambda}, a
#'   value between 0 and 1. This scalar is shared across all transfer inputs and
#'   controls propagation of the accumulated transfer effect \eqn{\zeta_t}.
#' @param tf.df Discount factor specification for the transfer function
#'   component. These discount factors control the evolution variances of the
#'   transfer states, separately from the deterministic decay rate
#'   \code{lam}. If \code{length(tf.df) = 1}, the value is shared by the
#'   \eqn{\zeta_t} state and the whole \eqn{\psi_t} block. If
#'   \code{length(tf.df) = 2}, it is interpreted as
#'   \code{c(df_zeta, df_psi_shared)}. If \code{length(tf.df) = k + 1}, where
#'   \eqn{k = ncol(X)}, the values are applied componentwise to
#'   \eqn{(\zeta_t, \psi_{1,t}, \dots, \psi_{k,t})}.
#' @param tf.m0 Prior mean of the transfer function component. Defaults to a
#'   zero vector of length \eqn{k+1}, where \eqn{k = ncol(X)}.
#' @param tf.C0 Prior covariance of the transfer function component. Defaults to
#'   the \eqn{(k+1)\times(k+1)} identity matrix.
#' @param vb_control Optional normalized VB control list passed to
#'   \code{\link{exdqlmLDVB}}. Use this to set common VB controls such as
#'   \code{max_iter}, \code{tol}, or warmup blocks for the transfer-augmented
#'   LDVB fit.
#'
#' @inherit exdqlmLDVB return
#'
#' @section Transfer-function return fields:
#' In addition to the standard \code{exdqlmLDVB()} return values, the returned
#' \code{model}, \code{df}, and \code{dim.df} entries correspond to the
#' transfer-function-augmented state-space model, with appended \eqn{\zeta_t}
#' and \eqn{\psi_t} states. The object also contains:
#' \itemize{
#'   \item \code{lam} - Single transfer-function decay-rate parameter
#'   \eqn{\lambda}.
#'   \item \code{median.kt} - Median number of time steps until the aggregated
#'   transfer effect \eqn{|x_t^\top \psi_{t-1}|} is less than or equal to
#'   \code{1e-3}.
#'   \item \code{transfer_input_names} - Column names of the transfer inputs
#'   after normalization of \code{X}.
#' }
#'
#' @param scale_model Optional [exal_scale()] observation specification.
#'   Uses the selected scale backend, with deterministic transitions allowed.
#'   The varying-scale fit stores observation_scale, observed, evolution and
#'   diagnostics. Conditional errors are retrospective. Score genuinely issued
#'   forecasts on withheld outcomes with [exal_score()].
#'   The scale engine integrates the structured shape and scale factor by
#'   quadrature. Its stopping tolerance is at most 1e-4. Initialize the
#'   location path through exps0. Free scalar shape and scale are updated
#'   jointly from that path, independently of gam.init and sig.init.
#' @param evolution Optional fixed innovation covariance, p by p matrix or
#'   p by p by T array. Supply unit discount factors with fixed evolution.
#'   Otherwise discount filtering is an algorithmic approximation.
#' @export
#'
#' @importFrom stats median
#'
#' @examples
#' \donttest{
#' data("scIVTmag", package = "exdqlm")
#' data("ELIanoms", package = "exdqlm")
#' old = options(exdqlm.max_iter = 20L)
#' y = scIVTmag[1:120]
#' X = ELIanoms[1:120]
#' trend.comp = polytrendMod(1, stats::quantile(y, 0.85), 10)
#' seas.comp = seasMod(365, c(1,2), C0 = 10*diag(4))
#' model = trend.comp + seas.comp
#' M1 = exdqlmTransferLDVB(
#'   y, p0 = 0.85, model = model, X = X,
#'   df = c(1,1), dim.df = c(1,4),
#'   gam.init = -3.5, sig.init = 15,
#'   lam = 0.38, tf.df = c(0.97,0.97),
#'   n.samp = 20, tol = 0.2, vb_control = list(max_iter = 20L),
#'   verbose = FALSE
#' )
#' X_multi = cbind(ELIanoms[1:120], scale(scIVTmag[1:120])[, 1])
#' M2 = exdqlmTransferLDVB(
#'   y, p0 = 0.85, model = model, X = X_multi,
#'   df = c(1,1), dim.df = c(1,4),
#'   gam.init = -3.5, sig.init = 15,
#'   lam = 0.38, tf.df = c(0.97, 0.99),
#'   n.samp = 20, tol = 0.2, vb_control = list(max_iter = 20L),
#'   verbose = FALSE
#' )
#' options(old)
#' }
exdqlmTransferLDVB <- function(y, p0, model, X, df, dim.df, lam, tf.df,
                               fix.gamma = FALSE, gam.init = NA,
                               fix.sigma = FALSE, sig.init = NA,
                               dqlm.ind = FALSE, exps0, tol = 0.1, n.samp = 200,
                               PriorSigma = NULL, PriorGamma = NULL,
                               tf.m0 = NULL, tf.C0 = NULL,
                               vb_control = NULL,
                               verbose = TRUE,
                               debug_shapes = FALSE, debug_every = 5, scale_model = NULL, evolution = NULL) {
  prep <- .prepare_transfer_inputs(
    y = y, X = X, model = model, df = df, dim.df = dim.df,
    lam = lam, tf.df = tf.df, tf.m0 = tf.m0, tf.C0 = tf.C0,
    dim.df_missing = !methods::hasArg(dim.df)
  )
  y <- prep$y
  X <- prep$X
  model <- prep$model
  df <- prep$df
  dim.df <- prep$dim.df
  tf.model <- prep$tf.model
  tf.model.df <- prep$tf.model.df
  tf.model.dim.df <- prep$tf.model.dim.df
  TT <- prep$TT
  p <- length(model$m0)

  # initialize quantile
  if (methods::hasArg(exps0)) {
    if (length(exps0) != TT) stop("exp0 must have same length as y")
  } else {
    if (!is.na(dim(model$GG)[3])) {
      if (dim(model$GG)[3] != TT) stop("time-varying dimension of GG does not match length of y")
    }
    GG = array(model$GG, c(p, p, TT)); model$GG = GG
    if (ncol(model$FF) > 1) {
      if (ncol(model$FF) != TT) stop("time-varying dimension of FF does not match length of y")
    }
    FF = matrix(model$FF, p, TT); model$FF = FF
    if(!is.null(scale_model) || !is.null(evolution)) exps0 <- rep(0,TT) else {
    init.dlm = dlm_df(y, model, df, dim.df, s.priors = list(l0 = 1, S0 = 1), just.lik = FALSE)
    exps0 = apply(FF * t(init.dlm$m), 2, sum) + stats::qnorm(p0, 0, sqrt(init.dlm$s[TT]))
    }
  }

  # fit transfer-function exdqlm
  tf.return = exdqlmLDVB(
    y = y, p0 = p0, model = tf.model,
    scale_model = scale_model, evolution = evolution,
    df = tf.model.df, dim.df = tf.model.dim.df,
    fix.gamma = fix.gamma, gam.init = gam.init,
    fix.sigma = fix.sigma, sig.init = sig.init,
    dqlm.ind = dqlm.ind, exps0 = exps0, tol = tol,
    n.samp = n.samp,
    PriorSigma = PriorSigma, PriorGamma = PriorGamma,
    vb_control = vb_control,
    verbose = verbose,
    debug_shapes = debug_shapes, debug_every = debug_every
  )
  tf.return$lam = prep$lam
  tf.return$median.kt = .transfer_median_kt(tf.model = tf.model, theta.out = tf.return$theta.out, X = X, lam = prep$lam)
  tf.return$transfer_input_names = prep$transfer_input_names

  # return results
  return(tf.return)
}
