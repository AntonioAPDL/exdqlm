# Source into an isolated research session. Supply a single set of named
# exalStaticLDVB arguments, excluding beta_prior. This helper explicitly
# requests the Gaussian log-scale approximation to the normalized RHS.
# Retain every attempt. Never select among starts using final test outcomes.
v05_multistart <- function(args, starts=c(.05,1), signal_tolerance,
                           approximation=c("gaussian","product_gaussian")) {
  approximation <- match.arg(approximation)
  stopifnot(is.list(args),!is.null(args$scale_model),length(starts)>=2,
            is.numeric(starts),all(is.finite(starts)),all(starts>0),!anyDuplicated(starts),
            length(signal_tolerance)==1L,is.finite(signal_tolerance),signal_tolerance>0)
  if ("beta_prior" %in% names(args) ||
      any(c("rhs_vb","init_tau","init_log_tau") %in% names(args$beta_prior_controls)))
    stop("This helper sets the normalized prior, Gaussian approximation and global starts")
  args$beta_prior <- "rhs"
  fits <- lapply(starts,function(tau) {
    a <- args
    a$beta_prior_controls <- c(a$beta_prior_controls,list(rhs_vb=approximation,init_tau=tau))
    tryCatch(do.call(exdqlm::exalStaticLDVB,a),error=identity)
  })
  tab <- do.call(rbind,lapply(seq_along(fits),function(i) {
    f <- fits[[i]]
    if (inherits(f,"error")) return(data.frame(start=starts[i],admissible=FALSE,
       objective=NA_real_,tau=NA_real_,error=conditionMessage(f)))
    value <- tail(f$diagnostics$elbo,1)
    ok <- isTRUE(f$converged) && is.finite(value) &&
      identical(f$diagnostics$objective,"quadrature") &&
      !isTRUE(f$diagnostics$grid_warning) && !isTRUE(f$diagnostics$scale_stalled) &&
      !isTRUE(f$beta_prior$summary$collapse_flag) && !isTRUE(f$beta_prior$summary$stalled) && !length(f$diagnostics$spd_repairs)
    data.frame(start=starts[i],admissible=ok,objective=value,tau=f$beta_prior$summary$tau,error="")
  }))
  accepted <- which(tab$admissible)
  candidate <- if (length(accepted)) accepted[which.max(tab$objective[accepted])] else NA_integer_
  gap <- if (length(accepted)>1) {
    Q <- do.call(cbind,lapply(fits[accepted],exdqlm::exal_quantile))
    max(apply(Q,1,function(r) diff(range(r))))
  } else NA_real_
  resolved <- all(tab$admissible) && is.finite(gap) && gap<=signal_tolerance
  list(attempts=tab,training_signal_range=gap,candidate=candidate,resolved=resolved,
       fit=if(resolved) fits[[candidate]] else NULL,all_fits=fits)
}
