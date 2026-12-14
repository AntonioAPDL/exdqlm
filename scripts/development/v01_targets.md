# V01 independent target ledger for exdqlm 1.1.2.9000

This document maps the exported fitters to densities and independent calculations. An identity between targets does not imply a particular chain has mixed or an approximation has converged. Recheck the code paths below after changing a default or a dispatch condition. All source paths below are relative to the repository root.

## Common observation model

Let $\tau=p_0$, $e_i=y_i-\mu_i$, $t_i=\sigma r_i>0$ and $\rho_p(u)=u(p-\mathbf1_{u<0})$. For $\gamma$ in $(L,U)$ define

$$
g(\gamma)=2\Phi(-|\gamma|)\exp(\gamma^2/2),\quad
p=\mathbf1_{\gamma<0}+(\tau-\mathbf1_{\gamma<0})/g(\gamma).
$$

The roots satisfy $g(L)=1-\tau$, $L<0$, $g(U)=\tau$, $U>0$. Set
$A=(1-2p)/[p(1-p)]$, $B=2/[p(1-p)]$, and $H=\gamma/p$ for negative shape or $\gamma/(1-p)$ otherwise. The target quantile is $\mu_i$, while $p$ is the auxiliary AL rate. Independent reference density from the half-normal convolution is

$$
f_i=\frac{p(1-p)}{t_i}\int_0^\infty
2\phi(h)\exp[-\rho_p(e_i/t_i-Hh)]\,dh.
$$

Split at any positive kink. At zero shape the integral reduces to the AL kernel with $p=\tau$. The marginal log Jacobian is $-\log\sigma-\log r_i$. The equivalent augmented representation takes independent $v_i\sim\mathrm{Exp}(\text{rate}=1/t_i)$ and $h_i\sim N(0,1)$ truncated to positive values, with $e_i\mid v_i,h_i\sim N(Av_i+t_iHh_i,Bt_iv_i)$. Thus the complete log density contributes $-3\log t_i/2$. The latent update for $v_i$ is GIG with index $1/2$, $\chi=(e_i-t_iHh_i)^2/(Bt_i)$ and $\psi=(2+A^2/B)/t_i$. For $h_i$ use positive truncation, precision $1+t_iH^2/(Bv_i)$ and natural parameter $H(e_i-Av_i)/(Bv_i)$. AL permits discarding $h_i$.

**Locations and checks.** `R/utils.R`, `R/gamma_bounds.R`, `R/exal.R` and `R/scale_kernels.R`. In `tests/testthat/test-scale-oracle.R` choose $p$ first, recover $\tau$ and independently integrate the convolution. Compare the CDF at zero with $\tau$, and the direct Gaussian times exponential product with each fixed and integrated scale kernel.

## Priors, support and conditional precision

Use $\mathrm{IG}(a,b)$ proportional to $s^{-a-1}\exp(-b/s)$ on $s>0$. For baseline scale the static default is IG(1,1), the dynamic default IG(2.1,1.1). Set `a_sigma,b_sigma` and `PriorSigma=list(a_sig=...,b_sig=...)` explicitly in matched comparisons. Default shape law is a standard Cauchy truncated to the working bounds. Dynamic `PriorGamma` sets Student location, scale and degrees of freedom via `m_gam,s_gam,df_gam`. Static `log_prior_gamma` may replace the law. For independent normalization divide the rescaled t density by the difference of standardized t CDFs at the bounds. The opt-in scale engine intersects accepted numerical bounds with refined roots and rejects fixed values on the endpoints.

On transforming $\ell=\log\sigma$, $\gamma=L+(U-L)u$, $u=\mathrm{logit}^{-1}(\eta)$ add $\ell+\log(U-L)+\log u+\log(1-u)$ only for free transformed coordinates. Native-scale integration already uses its own measure. A fixed parameter is a point mass. Never integrate it out or retain a prior contribution varying with other parameters.

For a Gaussian coefficient prior with precision $P$ and natural vector $h_0$, set $D_{ii}=1/(Bt_iv_i)$. The conditional precision is $P+X^\top DX$ and the natural vector is $h_0+X^\top D(y-Av-tHh)$, with rowwise products in the residual. LDVB takes expectations of these quantities including the joint shape-scale moments. Verify by quadratic expansion or a weighted augmented least squares solve.

### Static coefficient controls in `R/static_beta_prior.R`

| `beta_prior` | Law and defaults | Independent reference |
|---|---|---|
| `ridge` | $\beta\sim N(b_0,V_0)$, defaults zero and $10^6I$. $P=V_0^{-1}$, $h_0=Pb_0$. | Complete the square or integrate the one-coefficient posterior by pieces. |
| `rhs` | Active $j$ have centered normalized Gaussian prior with $P_j=1/(\kappa^2\lambda_j^2)+1/c^2$. Independent half-Cauchy scales $\lambda_j,\kappa$ have scale 1 and `tau0`. Slab $c^2\sim\mathrm{IG}(\nu/2,\nu s^2/2)$ or `zeta2_fixed`. | Keep $\frac12\sum_j(\log P_j-P_j\beta_j^2)$, add log hyperpriors and log-scale Jacobians. Compare with `.static_rhs_obj_eta`. MCMC slices are bounded by `eta_bounds`. LDVB has Laplace/delta and opt-in Gaussian log-scale updates. |
| `rhs_ns` | The hyperparameter kernel uses the product of a centered $N(0,\kappa^2\lambda_j^2)$ density on each active coefficient and a centered $N(0,c^2)$ factor. Conditional precision agrees with RHS. The normalization as a function of hyperparameters differs. | For $m$ active slopes, $c^2$ has conditional IG shape $a_\zeta+m/2$ and rate $b_\zeta+\sum\beta_j^2/2$. Local squared scales have IG shape 1 and global squared scale shape $(m+1)/2$ conditional on half-Cauchy auxiliaries. Compare `.static_rhs_ns_update_mcmc` and inverse moments in `.static_rhs_ns_update_vb`. |

Sparse priors ignore ridge parameters. Unless `shrink_intercept=TRUE`, column one is exempt with precision `intercept_prec` (default $10^{-16}$). Put the intercept first. Resolved defaults are `tau0=1, nu=4, s2=1`. RHS_NS accepts explicit `a_zeta,b_zeta` or maps `nu,s2` to the IG parameters, with the latter taking priority if both are given. Compare under matched fixed slabs before testing learned slabs. Record warmup, update schedules, bounds, precision repairs and collapse flags. Exclude warmup from retained draws. Numerical convergence alone does not establish satisfactory shrinkage.

## Scale model and weights

`R/scale_model.R` implements $r_i=1$, positive known offset, $\exp(z_i^\top\delta)$ or $1+z_i\delta$. For the log link the coefficient vector has a Gaussian prior with supplied mean and precision (zero and identity by default). The affine coefficient is uniform over user bounds ensuring strict positivity throughout the declared support. Use one column for affine and a full-rank intercept-free design for both learned links. Forecast covariates must obey matching columns and domain. Log extrapolation is opt-in.

Static masses $w_i\ge0$ give $\log\pi+\sum_i w_i\log f_i$ without rescaling. `R/scale_fit.R` drops zero rows and requires positive total mass. A nonunit retained weight switches `R/scale_mcmc.R` to marginal likelihood slices, including a Jacobian for log scale. Integrating a powered augmented density would change the target. `R/scale_ldvb.R` weights the entire local variational bound including entropy. Local optimal factors at fixed global moments retain their unweighted update, while global precision and sufficient statistics carry masses. Integer weights can be checked by exact row replication. Fractional weights require direct marginal integration.

For the augmented scale kernel or the corresponding expected log block, let $N_w=\sum w_i$ and take expectations of the displayed products as needed. With $d_i=e_i-Av_i$,

$$
k=-a-3N_w/2,\quad
x=2b+\sum_i w_i(2v_i+d_i^2/(Bv_i))/r_i,\quad
z=\sum_i w_i r_i H^2 h_i^2/(Bv_i).
$$

The kernel $\sigma^{k-1}\exp[-(x/\sigma+z\sigma)/2]$ is GIG, reducing to IG at $z=0$. The remaining shape term is $\log\pi(\gamma)-N_w\log(B)/2+\sum_i w_i Hh_i d_i/(Bv_i)$. Check the integrated kernel by quadrature in log scale with Jacobian, or use $2(x/z)^{k/2}K_k(\sqrt{xz})$ for $z>0$. A collapsed shape update immediately draws scale conditionally. A fixed scale uses the conditioned kernel throughout. The structured LDVB factor integrates separately on each side of zero with Gauss–Legendre nodes. Verify moments by adaptive integration even when adjacent grids agree.

## Exported fitters and reference calculations

Each fitter has a same-named file under `R/`. The observation law and defaults above apply throughout, with $\mu_i=X_i\beta$ for static fits and $\mu_t=F_t^\top\theta_t$ for dynamic fits. Static dispatch uses the scale engine whenever `scale_model`, `case_weights`, `fixed_gamma` or `fixed_sigma` is non-NULL. Dynamic MCMC and LDVB use it for `scale_model` or `evolution`. Otherwise the legacy algorithms run. Always compare like dispatch paths separately from statistical target equivalence.

| Export | Controls and implementation | Independent calculation |
|---|---|---|
| `exalStaticMCMC` | `al.ind` or `dqlm.ind` sets zero shape. Burn, retained count, thinning, initialization and three coefficient priors. Scale path supports slice or collapsed slice and compatible LDVB starts. Legacy proposals also include random walks, transformed and local Laplace variants. | Fixed-scale AL intercept posterior is a mixture of truncated Gaussians split at observations. On each interval the mean shifts by $V_0\sum_i w_i(\tau-\mathbf1_{y_i<\beta})/t_i$. Integrate over coefficients after marginalizing IG scale using $(b+\sum_i w_i\rho_\tau(e_i)/r_i)^{-a-N_w}$. See `scripts/development/v03_reference.R`. |
| `exalStaticLDVB` | Same static AL flag, prior and fixed controls. `max_iter,tol,n.samp`. Legacy structured or transformed Laplace/delta settings. Scale path uses structured quadrature, `nodes,node_tol,max_nodes` and beta/delta initialization. | Recompute the weighted expected log joint and entropy, Gaussian equations, GIG and truncated-normal moments. See `scripts/development/v04_refcheck.R` and `tests/testthat/test-scale-targets.R`. |
| `exdqlmMCMC` | `dqlm.ind`, `fix.gamma,gam.init,fix.sigma,sig.init`. State prior and transition below. Scale path uses FFBS and uncapped slice or collapsed slice. | Stack the state covariance and condition jointly as below. Compare path means, variances and lag covariances with FFBS draws. |
| `exdqlmLDVB` | Same dynamic fixed controls. `exps0` initializes signal. Scale path requires structured updates, uses `vb_control$max_iter` and caps tolerance at $10^{-4}$. | Dense conditioning at the Gaussian pseudo-observations, then direct marginal integration of scale-shape factors. |
| `exdqlmISVB` | Legacy dynamic discount model. `n.IS` controls importance samples, `n.samp` output. AL dispatches to `.run_dynamic_dqlm_cavi`. | Compare importance-weighted moments against low-dimensional quadrature, conditioning out fixed coordinates. Check weight concentration over seeds. |
| `exdqlmTransferMCMC` | Augments state with transfer effect and coefficients, forwards scale/evolution and MCMC controls. | Build augmented matrices explicitly, call `exdqlmMCMC` with equal RNG state and prior. |
| `exdqlmTransferLDVB` | Same augmentation, forwards `vb_control`, scale/evolution and initial signal. | Compare against direct `exdqlmLDVB` on identical augmented design and initial signal. |
| `exdqlmTransferISVB` | Legacy transfer wrapper with importance controls. | Compare against direct `exdqlmISVB` under matching initialization and random stream. |

## Dynamics and limits

With $\theta_0\sim N(m_0,C_0)$, $\theta_t=G_t\theta_{t-1}+\omega_t$, a supplied positive semidefinite `evolution` matrix or array fixes the innovation covariances $Q_t$ and requires unit discounts. Construct stacked prior $(m,C)$ by propagating the initial state and independent innovations. For stacked observation operator $M$, pseudo-data $b$ and diagonal noise $R$, compute $K=CM^\top(MCM^\top+R)^{-1}$ and posterior $(m+K(b-Mm),C-KMC)$. Remove missing observation rows while retaining transitions. No inverse of singular $Q_t$ is needed. See `R/scale_states.R` and `tests/testthat/test-scale-dynamic-oracle.R`.

With discounts, each block contributes $(1-d)/d$ times the corresponding block of the propagated filtering covariance. Cross-block innovation entries are zero. Recalculation as conditional sites change makes nontrivial discount fitting algorithmic. It does not certify a fixed-$Q$ posterior. For transfer fits, `R/transfer_function_helpers.R` appends $\zeta_t=\mathrm{lam}\,\zeta_{t-1}+X_t^\top\psi_{t-1}+\omega_{\zeta,t}$ and random-walk $\psi_t$. Add $\zeta_t$ to the signal. The appended initial block defaults to zero mean and identity covariance, independent of the original state. Require $0<\mathrm{lam}<1$, compatible `tf.df` blocks and augmented dimensions for fixed evolution.

Dynamic fits have no case-mass or static sparse-prior interface. Neither ISVB wrapper supports varying scale or explicit evolution. Scale MCMC excludes legacy custom latent, theta and shape kernels, joint state sampling and ISVB initialization. Static scale LDVB rejects legacy `ld_controls`. Static scale MCMC requires one shape substep and no global eta jumps. Calibration and forecast reporting operate downstream and do not modify posterior draws.

## Executed reduction checks

Run `Rscript scripts/development/v01_identities.R /fresh/identities.csv` against the installed branch. With a matched two-coefficient Gaussian prior, identical design, fixed AL scale and converged structured LDVB, unit masses, zero fixed exAL shape and known unit multipliers each reproduced the baseline coefficient mean and covariance exactly. With identity transitions and zero innovation covariance every smoothed state agreed to within $5\times10^{-15}$. These checks cover a deterministic fixture. They leave sparse posterior calibration, tail accuracy, chain precision and broader sampling claims to their own validation studies.
