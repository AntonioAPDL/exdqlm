#' k-step-ahead quantile forecasts
#'
#' Computes filtered and \code{k}-step-ahead forecast quantiles from a fitted
#' dynamic quantile model. The returned \code{exdqlmForecast} object can be
#' printed, summarized, plotted with \code{plot()}, or passed to
#' \code{\link{diagnostics}} with held-out observations.
#'
#' @param future_scale Positive future offsets or log/affine matrix with k rows.
#' @param future_evolution Fixed covariance matrix or array with k slices.
#' @param discount_forecast Add discount inflation to the previous covariance
#'   (legacy) or to the propagated covariance.
#' @param joint_path Simulate coherent trajectories from aligned terminal
#'   draws on the opt-in state path. Requires return.draws = TRUE.
#' @param predictive_method For scale fits with draws, estimate the predictive
#'   quantile empirically or by inverting the mean conditional CDF at each
#'   horizon. The latter integrates out observation noise for fixed draws
#'   of the parameters and future states.
#' @param start.t Integer index at which forecasts start (must be within the span of the fitted model in \code{m1}).
#' @param k Integer number of steps ahead to forecast.
#' @param m1 A fitted dynamic \code{exdqlmFit} object, such as an object
#'   returned by [exdqlmLDVB()], [exdqlmMCMC()], or legacy [exdqlmISVB()].
#' @param fFF Optional state vector(s) for the forecast steps. A numeric matrix with
#'   \eqn{q} rows and either 1 column (non–time-varying) or \code{k} columns (time-varying).
#'   Its dimension must match the fitted model in \code{m1}.
#' @param fGG Optional evolution matrix/matrices for the forecast steps. Either a numeric
#'   \eqn{q \times q} matrix (non–time-varying) or a \eqn{q \times q \times k} array (time-varying).
#'   Its dimensions must match the fitted model in \code{m1}.
#' @param plot Logical value indicating whether to immediately plot filtered
#'   and forecast quantiles with equal–tailed credible intervals. Default is
#'   \code{FALSE}; the preferred workflow is to save the returned object and
#'   call \code{plot()} on it.
#' @param add Logical value indicating whether to add the forecasted quantiles to the current plot.
#'   Default is \code{FALSE}.
#' @param cols Character vector of length 2 giving the colors for filtered and forecasted
#'   quantiles respectively. Default \code{c("purple","magenta")}.
#' @param cr.percent Numeric in \code{(0, 1)} indicating the probability mass for the credible
#'   intervals (e.g., \code{0.95}). Default \code{0.95}.
#' @param return.draws Logical; if \code{TRUE}, the function also returns a
#'   matrix of posterior predictive forecast draws in \code{samp.fore}. Default
#'   is \code{FALSE}.
#' @param n.samp Optional positive integer specifying how many forecast draws to
#'   return when \code{return.draws = TRUE}. If omitted, all available posterior
#'   \eqn{(\sigma,\gamma)} draws from \code{m1} are used.
#' @param seed Optional integer random seed used only for forecast-draw
#'   generation when \code{return.draws = TRUE}. If provided, the previous
#'   \proglang{R} RNG state is restored on exit.
#'
#' @return An object of class "\code{exdqlmForecast}" containing the following:
#' \itemize{
#'   \item \code{start.t} Integer index at which forecasts start (within the span of the fitted model in \code{m1}).
#'   \item \code{k} Integer number of steps ahead forecasted.
#'   \item \code{m1} The fitted exDQLM model object used to initialize the forecast.
#'   \item \code{cr.percent} The probability mass for the credible
#'   intervals (e.g., \code{0.95}).
#'   \item \code{fa} Forecast state mean vectors (\eqn{q \times k} matrix).
#'   \item \code{fR} Forecast state covariance matrices (\eqn{q \times q \times k} array).
#'   \item \code{ff} Forecast quantile means (length-\code{k} numeric).
#'   \item \code{fQ} Forecast quantile variances (length-\code{k} numeric).
#'   \item \code{samp.fore} Optional posterior predictive forecast draws
#'   (\code{k x n.samp}) returned when \code{return.draws = TRUE}.
#' }
#' Scale fits require a prefix ending at start.t and explicit future designs.
#' With draws, signal_draws stores simulated locations, draw_index identifies
#' their aligned parameter draws and predictive_quantile estimates the fitted
#' level of the observation distribution. ff remains the mean latent signal.
#' Marginal forecasts independently simulate accumulated innovations for
#' each horizon. Use joint_path for cross-horizon inference.
#'
#' @examples
#' \donttest{
#'  # Toy example
#'  data("scIVTmag", package = "exdqlm")
#'  old = options(exdqlm.max_iter = 20L)
#'  y = scIVTmag[1:100]
#'  model = polytrendMod(1, stats::quantile(y, 0.85), 10)
#'  M0 = exdqlmLDVB(y, p0 = 0.85, model, df = c(0.98), dim.df = c(1),
#'                   dqlm.ind = TRUE, sig.init = 15, n.samp = 30,
#'                   verbose = FALSE)
#'  M0.forecast = predict(M0, start.t = 90, k = 10,
#'                               return.draws = TRUE, n.samp = 50, seed = 123)
#'  M0.forecast
#'  plot(M0.forecast)
#'  dim(M0.forecast$samp.fore)
#'  options(old)
#' }
#'
#' @export

exdqlmForecast = function(start.t,k,m1,fFF=NULL,fGG=NULL,plot=FALSE,add=FALSE,cols=c("purple","magenta"),cr.percent=0.95,
                          return.draws=FALSE,n.samp=NULL,seed=NULL,
                          future_scale=NULL, future_evolution=NULL,
                          discount_forecast=c("legacy","propagated"), joint_path=FALSE,
                          predictive_method=c("empirical","mixture")){

  # check inputs
  y = m1$y
  p = dim(m1$model$GG)[1]
  TT = dim(m1$model$GG)[3]
  if(!is.exdqlmFit(m1)){
    stop("m1 must be a fitted dynamic exdqlmFit object from 'exdqlmLDVB()', 'exdqlmMCMC()', or legacy 'exdqlmISVB()'")
  }
  .scale_count(start.t)
  .scale_count(k)
  if (start.t>TT) stop("start.t exceeds the fitted length")
  if (!is.logical(joint_path) || length(joint_path)!=1 || is.na(joint_path))
    stop("joint_path must be TRUE or FALSE")
  predictive_method <- match.arg(predictive_method)
  if(length(cr.percent)!=1 || !is.finite(cr.percent) || cr.percent<=0 || cr.percent>=1){
    stop("cr.percent must be between 0 and 1")
  }
  if(!is.logical(return.draws) || length(return.draws)!=1 || is.na(return.draws)){
    stop("return.draws must be TRUE or FALSE")
  }
  plot = .exdqlm_validate_plot_flag(plot)
  if(!is.null(n.samp)){
    n.samp = suppressWarnings(as.integer(n.samp)[1])
    if(!is.finite(n.samp) || n.samp<=0){
      stop("n.samp must be a positive integer")
    }
  }
  if(!is.null(seed)){
    seed = suppressWarnings(as.integer(seed)[1])
    if(!is.finite(seed)){
      stop("seed must be a finite integer")
    }
  }
  half.alpha = (1 - cr.percent)/2
  if (is.null(fFF) && !is.null(fGG)) stop("Provide fFF together with fGG")
  if(is.null(fFF)){
     if(TT-start.t < k){ stop("fFF and fGG must be provided for forecasts extending past the length of the estimated exdqlm")}
     fFF = m1$model$FF[,(start.t+1):(start.t+k),drop=FALSE]
     fGG = m1$model$GG[,,(start.t+1):(start.t+k),drop=FALSE]
  }else{
    if(is.null(fGG)){ stop("fGG must be provided when fFF is provided") }
    if(is.null(dim(fFF))){
      if (!length(fFF)%in%c(p,p*k)) stop("Invalid length of fFF")
      fFF = matrix(fFF,nrow=p)
    }else{
      fFF = as.matrix(fFF)
    }
    if(nrow(fFF) != p){ stop("dimension of fFF must match the estimated exdqlm") }
    if(!any(ncol(fFF) == c(1,k))){ stop("fFF must have either 1 (non-time-varying) or k (time-varying) columns")}
  }
  if(ncol(fFF) == 1 && k > 1){
    fFF = matrix(rep(fFF[,1],k),p,k)
  }else{
    fFF = matrix(fFF,p,k)
  }
  fGG.dim = dim(fGG)
  if(is.null(fGG.dim)){
    stop("fGG must be either a matrix (non-time-varying) or an array of depth k (time-varying)")
  }
  if(length(fGG.dim) == 2){
    if(any(fGG.dim != c(p,p))){ stop("dimension of fGG must match the estimated exdqlm") }
    fGG = array(rep(as.matrix(fGG),k),c(p,p,k))
  }else if(length(fGG.dim) == 3){
    if(any(fGG.dim[1:2] != c(p,p))){ stop("dimension of fGG must match the estimated exdqlm") }
    if(fGG.dim[3] != k){
      stop("fGG must be either a matrix (non-time-varying) or an array of depth k (time-varying)")
    }
    fGG = array(fGG,c(p,p,k))
  }else{
    stop("fGG must be either a matrix (non-time-varying) or an array of depth k (time-varying)")
  }

  if (!is.numeric(fGG) || !is.numeric(fFF) || any(!is.finite(fGG)) || any(!is.finite(fFF)))
    stop("Provide finite numeric future designs")
  discount_forecast <- match.arg(discount_forecast)
  sm <- m1$observation_scale
  if (predictive_method=="mixture" && (is.null(sm) || !return.draws))
    stop("Predictive mixture inversion requires a scale fit and return.draws = TRUE")
  Znew <- .scale_new(sm, future_scale, k)
  if (!is.null(m1$evolution) && is.null(future_evolution))
    stop("Supply future_evolution for fixed evolution forecasts")
  if (is.null(m1$evolution) && !is.null(future_evolution))
    stop("Unexpected future_evolution for a discount fit")
  Q <- .scale_cov(future_evolution,p,as.integer(k))
  if (joint_path && (!return.draws || is.null(sm) || start.t != TT))
    stop("Joint paths require aligned terminal samples and return.draws = TRUE")
  if (!is.null(sm) && start.t != TT)
    stop("Refit a prefix ending at the forecast origin")
  df.mat <- make_df_mat(m1$df, m1$dim.df, p)
  fm <- m1$theta.out$fm[,start.t]
  fC <- matrix(m1$theta.out$fC[,,start.t],p)
  fa <- matrix(NA_real_,p,k)
  fR <- innovations <- array(NA_real_,c(p,p,k))
  ff <- fQ <- numeric(k)
  for (i in seq_len(k)) {
    g <- matrix(fGG[,,i],p)
    previous <- if(i==1) fC else matrix(fR[,,i-1],p)
    fa[,i] <- g%*%(if(i==1) fm else fa[,i-1])
    P <- g%*%previous%*%t(g)
    innovations[,,i] <- if(!is.null(Q)) Q[,,i] else
      df.mat*(if(discount_forecast=="legacy") previous else P)
    fR[,,i] <- P+innovations[,,i]
    ff[i] <- t(fFF[,i])%*%fa[,i]
    fQ[i] <- t(fFF[,i])%*%matrix(fR[,,i],p)%*%fFF[,i]
  }

  samp.fore = NULL
  if(return.draws){
    sigma.draws = as.numeric(m1$samp.sigma)
    if(length(sigma.draws)==0){
      stop("m1 must contain posterior sigma draws when return.draws = TRUE")
    }
    if(isTRUE(m1$dqlm.ind) || is.null(m1$samp.gamma)){
      gamma.draws = rep(0,length(sigma.draws))
    }else{
      gamma.draws = as.numeric(m1$samp.gamma)
    }
    if(length(gamma.draws)==0){
      gamma.draws = rep(0,length(sigma.draws))
    }
    if (!is.null(sm) && (length(sigma.draws)!=length(gamma.draws) ||
        !identical(dim(m1$samp.theta),c(p,TT,length(sigma.draws))) ||
        (!is.null(sm$draws) && nrow(sm$draws)!=length(sigma.draws)) ||
        (!isTRUE(m1$dqlm.ind) && is.null(m1$samp.gamma)) ||
        any(!is.finite(sigma.draws)) || any(sigma.draws<=0) ||
        any(!is.finite(gamma.draws)))) stop("Forecast draws must be finite and aligned")
    n.available = min(length(sigma.draws),length(gamma.draws))
    sigma.draws = sigma.draws[1:n.available]
    gamma.draws = gamma.draws[1:n.available]
    if(is.null(n.samp)){ n.samp = n.available }

    if(!is.null(seed)){
      has.seed = exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
      if(has.seed){
        old.seed = get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
      }
      on.exit({
        if(has.seed){
          assign(".Random.seed", old.seed, envir = .GlobalEnv)
        }else if(exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)){
          rm(".Random.seed", envir = .GlobalEnv)
        }
      }, add = TRUE)
      set.seed(seed)
    }

    draw.index = if(n.samp <= n.available){
      1:n.samp
    }else{
      sample.int(n.available,size=n.samp,replace=TRUE)
    }
    sigma.draws = sigma.draws[draw.index]
    gamma.draws = gamma.draws[draw.index]

    if (!is.null(sm)) {
      # Preserve posterior dependence between terminal state and parameters
      # in both modes, including when resampling draws with replacement.
      states <- matrix(m1$samp.theta[,TT,draw.index,drop=FALSE],p,n.samp)
      q.fore <- matrix(0,k,n.samp)
      acc <- matrix(0,p,p)
      for (i in seq_len(k)) {
        g <- matrix(fGG[,,i],p)
        states <- g%*%states
        W <- matrix(innovations[,,i],p)
        if(joint_path) {
          states <- states+.scale_root(W)%*%matrix(stats::rnorm(p*n.samp),p)
          q.fore[i,] <- crossprod(fFF[,i],states)
        } else {
          acc <- g%*%acc%*%t(g)+W
          v <- sum(fFF[,i]*(acc%*%fFF[,i]))
          q.fore[i,] <- crossprod(fFF[,i],states)+stats::rnorm(n.samp,sd=sqrt(max(0,v)))
        }
      }
    } else {
      q.fore = sweep(matrix(stats::rnorm(k*n.samp),k,n.samp),1,sqrt(pmax(fQ,0)),"*") + ff
    }
    obs_scale <- matrix(vapply(seq_len(n.samp),function(j)
      sigma.draws[j]*.scale_draw(sm,Znew,draw.index[j]),numeric(k)),k,n.samp)
    .scale_positive(obs_scale)
    samp.fore = vapply(seq_len(n.samp),function(j){
      rexal(k,p0=m1$p0,mu=q.fore[,j],
            sigma=obs_scale[,j], gamma=gamma.draws[j])
    }, numeric(k))
    samp.fore = matrix(samp.fore, nrow = k, ncol = n.samp)
  }

  retlist = list(start.t=start.t,k=k,cr.percent=cr.percent,m1=m1,fa=fa,fR=fR,ff=ff,fQ=fQ,samp.fore=samp.fore)
  if(!is.null(sm) || discount_forecast!="legacy") {
    retlist$evolution <- if(!is.null(Q)) "fixed_covariance" else discount_forecast
    retlist$joint_path <- joint_path
    if(return.draws) {
      retlist$signal_draws <- q.fore
      retlist$draw_index <- draw.index
      retlist$predictive_method <- predictive_method
      retlist$predictive_quantile <- if (predictive_method=="empirical") {
        apply(samp.fore,1,stats::quantile,probs=m1$p0,type=1,names=FALSE)
      } else {
        vapply(seq_len(k),function(i) {
          # Every conditional CDF crosses p0 at its own location. Their
          # extrema therefore bracket the mixture quantile exactly.
          limits <- range(q.fore[i,])
          if (limits[1]==limits[2]) return(limits[1])
          target <- function(x) mean(vapply(seq_len(n.samp),function(j)
            pexal(x,m1$p0,q.fore[i,j],obs_scale[i,j],gamma.draws[j]),numeric(1)))-m1$p0
          stats::uniroot(target,limits,tol=1e-9,check.conv=TRUE)$root
        },numeric(1))
      }
    }
  }
  class(retlist) <- "exdqlmForecast"

  # plot forecast
  if(plot){ plot(retlist, cols = cols, add = add) }

  # return forecast distributions
  return(retlist)
}
