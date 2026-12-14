# R006 migration guide for Q-DESN

Reviewed baseline main e51045a4324901cced27ca2aaa22569afbc8e0e6. R005 code c493ad0acef0392b08d38819489ccebcb3aa7d57. R006 package implementation a87be95376353df61be44d039b65d365738c4466.

## Choose the model before choosing a wrapper

Keep the main calling convention. All 46 main exports keep their existing formal argument prefixes, order and defaults. R005 and R006 have identical exported signatures. Relative to main there are nine new functions and seven functions with trailing optional arguments. See final/main.csv, final/r005.csv and final/api.log in the evidence. The version string is insufficient to identify a build.

| Call | Statistical meaning | Migration action |
| --- | --- | --- |
| Dynamic with scale_model=NULL and evolution=NULL | Historical discount implementation. Reduced AL uses CAVI. Legacy exAL LDVB uses structured quadrature by default. ISVB is a separate importance approximation. | Keep for historical comparisons. Use the native fields below. |
| Dynamic with scale_model=exal_scale() | Explicit constant relative multiplier, distinct implementation of local updates, initialization, stopping, state sampling and prediction. Baseline sigma remains free unless fixed. | New analysis arm. Do not fill a missing scale argument automatically. |
| Dynamic with evolution=Q | Explicit state engine even if scale_model is NULL. Q is the state innovation covariance and requires unit discounts. | Supply only if the paper specifies this state law. A zero Q and an estimated discount model answer different questions. |
| Dynamic with df below one and no Q | Discount-based evolution driven by filtered covariances. | Treat as algorithmic discounting. Do not claim exact fixed-Q Bayesian inference. |
| Static with all new arguments NULL | Historical single-level readout. | Keep priors, intercept and initialization fixed. |
| Static with scale_model, case_weights, fixed_gamma or fixed_sigma supplied | Explicit engine even for constant r, equal weights or fixed parameters. Nonunit case masses in MCMC use a marginal powered likelihood. | Record the trigger. Distinguish powered likelihood refits, augmented unit-mass sampling and weighted VB. |
| Transfer | Augmented state design passed through the corresponding dynamic route. | Use the transfer wrapper and its complete model. Preserve augmented dimension, lam, tf.df, covariates and initial covariance. ISVB has no new scale interface. |

Legacy fixed nonzero gamma and/or fixed sigma now use structured point masses or the correct conditional factors. An explicitly requested two-dimensional Laplace factor with a fixed exAL coordinate raises an error. Use structured for that case. Fixed gamma at zero reduces to AL. Supply strictly interior free shape starts and positive scales. For static AL set al.ind=TRUE. For dynamic AL set dqlm.ind=TRUE. A free exAL fit initialized at zero remains free. Static and dynamic default inverse-gamma priors differ. Compare only after deliberately matching priors. In the examples below 2.1 and 1.1 are the dynamic defaults, not a recommendation to change a study prior.

## Constant observation scale examples

The caller supplies the response prefix y, tau in (0,1), matching model M, discount vector df, block dimensions dims and static design X. Run once with al=TRUE and once with al=FALSE. B, burn and keep are user-chosen simulation budgets. Set seeds per run. Use named arguments. The smoke examples in article_smoke.R use tiny budgets solely to verify wiring.

    legacy <- list(y=y, p0=tau, model=M, df=df, dim.df=dims,
                   dqlm.ind=al, fix.sigma=FALSE, verbose=FALSE)
    v <- do.call(exdqlmLDVB, c(legacy, list(n.samp=B,
                      vb_control=list(max_iter=600L), tol=1e-5)))
    stopifnot(isTRUE(v$converged))
    m <- do.call(exdqlmMCMC, c(legacy, list(n.burn=burn, n.mcmc=keep,
                      mh.proposal="collapsed_slice", init.from.vb=TRUE,
                      vb_init_fit=v)))

Keep M, df and dims from the original model. The AL route ignores the exAL shape transition. For the explicit alternative, first choose the intended evolution law.

    sm <- exal_scale(nodes=48L, node_tol=.001, max_nodes=1536L)
    d <- c(legacy, list(scale_model=sm))
    # Only for a specified fixed Q with all df equal to one
    # d$evolution <- Q
    ve <- do.call(exdqlmLDVB, c(d, list(n.samp=B, tol=1e-6,
                         vb_control=list(max_iter=600L))))
    stopifnot(isTRUE(ve$converged), !isTRUE(ve$diagnostics$grid_warning),
              !isTRUE(ve$diagnostics$scale_stalled))
    me <- do.call(exdqlmMCMC, c(d, list(init.from.vb=TRUE, vb_init_fit=ve,
                        mh.proposal="collapsed_slice", n.burn=burn, n.mcmc=keep)))

    s <- list(y=y, X=X, p0=tau, al.ind=al, scale_model=sm,
              beta_prior="ridge", b0=rep(0,ncol(X)), V0=diag(ncol(X)),
              a_sigma=2.1, b_sigma=1.1, verbose=FALSE)
    vs <- do.call(exalStaticLDVB, c(s, list(max_iter=600L,tol=1e-6,n.samp=B)))
    stopifnot(isTRUE(vs$converged), !isTRUE(vs$diagnostics$grid_warning),
              !isTRUE(vs$diagnostics$scale_stalled))
    ms <- do.call(exalStaticMCMC, c(s, list(init.from.vb=TRUE, vb_init_fit=vs,
                        mh.proposal="collapsed_slice", n.burn=burn, n.mcmc=keep)))

For historical static fits omit scale_model, case_weights and fixed_* entirely and retain the historical prior arguments. Fixed known scale in the dynamic API uses fix.sigma=TRUE, sig.init=s0. Static fixed_sigma=s0 selects the explicit engine. A known multiplier r still leaves sigma unknown. Use the same level and design column order in each prefix. For log scale omit a redundant scale intercept, center and transform using training rows only and save those transforms. For affine scale enforce positivity over the entire forecast support.

## Warm-start contract

Supply one of a prefit, controls to construct a fit, or a cold start. With a prefit set init.from.vb=TRUE, vb_init_fit=v and omit vb_init_controls and nested mcmc_control$vb_warm_start_control. Explicit dynamic MCMC rejects both together. Historical entry points may accept both, which can obscure which object was used. Do not modify the package to accept ambiguous combinations. For internal explicit warm starts omit the prefit and use vb_init_controls=list(max_iter=600L,tol=1e-6). For a cold chain set init.from.vb=FALSE and omit both. Verify warm-start diagnostics. An internally generated unconverged initializer can still seed a chain.

Use the same prefix, response order, level, priors, basis, state law, fixed coordinates, weights and scale transforms. Inspect convergence, node refinement, optimizer and repair flags yourself. Compatibility checks vary by route. Never carry the whole old fit into a new prefix as a matching prefit. Explicit dynamic prefit initialization extracts shape, scale and scale coefficients as applicable. It does not transplant an entire state trajectory. Legacy starts can consume state and local expectations. Keep at least one cold or dispersed independent start. Exclude adaptation and all frozen phases from inference.

## Field map and forecast convention

| Quantity | Legacy dynamic VB | Explicit dynamic VB |
| --- | --- | --- |
| Scale | exAL gammasig.out$E.sigma, AL sig.out$E.sigma | qsiggam$sigma_mean, AL also qsig$E_sigma |
| Shape | gammasig.out$E.gam, AL fixed zero | qsiggam$gamma_mean, AL fixed zero |
| Positive latent | sts.out$E.sts and E.sts2 when active | qs$E_s and E_s2 when active |
| Mixture latent | vts.out$E.uts and E.inv.uts | qv$E_v and E_inv_v |
| State | theta.out$sm, sC, fm, fC | same labels, different summary construction |
| Scale metadata | no observation_scale on ordinary historical fits | observation_scale, observed, evolution and diagnostics |

These are dynamic field mappings. A legacy static fit has its own qbeta and qsiggam/qsig representation. Inspect names, class and dimensions before reading. Do not use partial matching. Explicit local factors may contain observed rows only. Expand using observed and leave missing rows missing. Preserve structural absence of the positive latent under AL. E[1/v] is generally different from 1/E[v]. An AL object may omit samp.gamma. Use zero only after verifying the AL flag.

State draws are p × T × S. Static beta draws are S × p. Predictive matrices are T × S in the dynamic fits and k × S for future observations. Confirm all axes, especially for singleton dimensions and coda objects. Never infer the time axis by sorting dimensions. State means are p × T. Covariances are p × p × T. Check F_t' C_t F_t, off-diagonal covariances and lag covariances.

Legacy LDVB and ISVB state draws are independent across times conditional on their fitted Gaussian marginals. The covariance fix does not add lag dependence. Legacy MCMC uses FFBS on its ordinary state route. Legacy theta.out can be a conditional smoother evaluated at a selected draw. Use aligned saved trajectories for posterior summaries. Explicit VB uses backward joint Gaussian draws. Explicit MCMC retains paths and empirical terminal state moments. Retrospective standardized errors and smoothed paths are unsuitable as real-time forecast errors.

At each origin refit on the released prefix or validate an equivalent online filter. Future outcomes must be excluded from inference, covariates, transformations, priors tuned on data, model selection and calibration. Mask unavailable values using a supported missing-data route. For explicit forecast calls start.t must equal the prefix length. Supply fFF, fGG and matching future_scale and future_evolution as needed. Preserve discount_forecast="legacy" for replay. A change to "propagated" is a separate arm. Use return.draws=TRUE and joint_path=TRUE for explicit joint forecasts. The legacy Gaussian forecast generator does not supply equivalent cross-horizon paths.

ff and fQ summarize the state signal, excluding future observation noise. For independent direct reporting on a k × S observation matrix use

    q8 <- apply(fc$samp.fore, 1, stats::quantile, probs=tau, type=8, names=FALSE)

Empirical predictive_quantile and exal_path_quantiles use type 1. The latter expects S × k paths. Mixture inversion is a third action. Keep the type-8 adapter in the article. For recursive MQ-DESN first reconstruct the article's conditional-grid inversion, path recursion, row coupling and reporting uniforms. Apply type 8 only at the stage that originally used it. Averaging a grid and simulating from each ordered row can give different forecasts.

## Calibration and uncertainty

Save immutable raw fits and issued forecasts. For a static fit predict(exal_calibrate(vs, method="standardized")) returns a data frame with raw, shift and corrected. For held-out residuals supply split=TRUE and aligned y, X and scale_data. For dynamic output use exal_rolling records and exal_calibrate(records, method=..., as_of=origin). Check training_end, available_time, target_time, horizon, level, series and method_id. Never calibrate a simulated transition twice.

With e=y−m and r>0, global adds the weighted residual quantile. Standardized adds r times the quantile of e/r. Risk uses weights w*r on e/r, which minimizes empirical pinball loss along that direction. For constant r all three agree. None guarantees conditional calibration. Posterior predictive CDF inversion estimates a quantile. A separately learned probability or PIT recalibration map requires independent validation, monotonicity, endpoint and tail checks. No general probability-calibration guarantee is provided here.

Keep raw posterior intervals, weighted-refit intervals for an estimator and intervals for a new response separate. For shared data use common Bayesian bootstrap weights through all stages. Repeat multistart and model selection if their uncertainty is targeted. Validate every refit and preserve failure counts. Independent splits use independent masses. Dependent origins require resampling whole histories or justified blocks, with lead overlap, effective block counts and regime shifts reported. No generic 95% guarantee follows.
