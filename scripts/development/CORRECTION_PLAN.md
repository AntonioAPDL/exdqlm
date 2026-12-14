# R004 | Completion plan for exdqlm and Q-DESN

14 December 2026. This is a proposed work programme. The current evidence supports controlled ridge pilots. The numbered stages below define the work remaining after the R003 review. Start stages 1 and 2 together. Stage 3 supplies numerical references for stages 4 and 5. Stage 6 requires the relevant earlier checks. Stage 7 records the decision for each claim separately.

## 1   Freeze the baseline and divide ownership

### Package owner · V01, V10, V11
Check out feature/exdqlm-scale-calibration-vnext in a new worktree. Record the remote commit and tree. The original R003 local tree was 55ce31193afa4152f79544701ea325933f1fa4fb at acd965b. The package version alone cannot identify a build. Keep the R003 archive private. Verify SHA256SUMS, run verify_evidence.R and run validation.sh in quick mode as described in VALIDATION.md. Save stdout, stderr and exit status.

Compare the new checkout with the frozen package and scripts. Reproduce the four reductions, 46 baseline interfaces, nine legacy outputs and the archived article operator before editing inference. Preserve the R backend as a numerical reference. Use a new installation and result directory per candidate. Record R, compiler, BLAS, dependency versions and worker counts.

### Article owner · V09, V11
Start the article audit immediately on a separate worktree. First determine which package code the joint and independent fitters actually invoke. Trace copied R functions, compiled routines and locally patched namespaces. Record the loaded package path and hash of each shared library. Map each call to its prior, scale, shape, likelihood power, update and forecast action.

### Decision and evidence
Return a manifest keyed by study, history, model, engine, seed and attempt. Include hashes of raw inputs, fitted transforms, design, eligible labels and settings. Fail on an unexplained mismatch. Retain the failing fixture and repair the first divergent stage before scoring. Never overwrite a baseline or count a retry as a new history.

Maintain separate decisions for software correctness, point forecasts, posterior uncertainty and release. A failed interval test limits interval claims. An unresolved fitter prevents that fitter from entering the primary comparison.

## 2   Reconstruct the article before changing it

### Recover the original experiment
Use the December article projection 13e6e02 and research closeout cbaef58 as starting references. Verify all 22 pinned blobs and the normal-bridge override. Recover per-chain draws, selected reservoirs, fits, per-origin arrays, training transformations, oracle paths, selection logs and release calendars. Record missing objects explicitly. Reconcile development-only selection in the text with performance-based retention in the supplement from dated code and records.

If chronology or caches cannot be recovered, label historical results descriptive. Run a newly registered replication on independent histories with a locked training-only selection rule. Do not describe it as an exact replay. Keep the November mean-feature forecast separate from December's pooled response quantile.

### Verify the four original cells
Cross independent and joint readouts with AL and exAL under both VB and MCMC. Preserve the original priors and joint dependence, including any sharing or tempering. Match every design column, intercept rule, activation, lag, warmup, initial state and transformation. Perturb unavailable outcomes and require identical earlier forecasts. Compare one-step teacher-forced output, then a single path, then the entire reporting distribution under saved uniforms.

Reproduce the archived settings first. The December design uses 1,300 training observations, 33 origins, 30 leads, 126 posterior rows, 16 paths per row and 32 reporting strata. Preserve a parameter row along each trajectory. Use separate propagation uniforms, ordering, interpolation and the archived exponential tail cap. Pool equal mass per row and compute type 8 quantiles. Score twice the trapezoidal sum of pinball losses on the original grid. Report mean draw loss separately.

### Stop or proceed
Return a stage-by-stage difference table. Require exact keys and masks, and propose a scaled deterministic tolerance of 10⁻⁹ on the same platform. Compare stochastic discrepancies with paired Monte Carlo error. Restore the earliest mismatch before proceeding. If the article uses a distinct RHS implementation, test that implementation directly before attributing any package failure to the article.

## 3   Establish reliable posterior and numerical references

### MCMC · V02, V03
Reproduce the nine AL integration cases and the 24 monitored quantities. Progress to unknown exAL shape, one log-scale predictor, affine scale, then sparse models. Verify the target after integrating local variables for fractional masses. Count the prior once. Check fixed parameters and confirm that a collapsed shape draw immediately redraws the integrated scale.

Use four dispersed chains. Start with 2,000 warmup and 8,000 retained draws per chain. Double the retained budget to 16,000 and 32,000 if needed. Check rank-normalized and folded split R-hat below 1.01, bulk ESS above 1,000, tail ESS above 400 and mean MCSE below 2% of posterior SD. Monitor scale, shape, active slopes, effective shrinkage, tail quantiles, pooled forecast summaries and score. For near-constant quantities use absolute errors and document degeneracy.

All 32 archived article MCMC cells exceeded the maximum quantile-functional R-hat threshold. Inspect per-chain traces, rank plots and between-chain disagreement. Separate parameter mixing from path noise by reusing a common reporting bank and independently doubling it. At the cap, classify unresolved cells as ineligible references. Compare alternative parameterizations on the same posterior before extending again.

### Quadrature and extreme tails · V02, V04
In R/scale_fit.R, R/scale_ldvb.R and the scale kernels, compare 48, 96, 192, 384, 768 and 1,536 nodes per branch where needed. Track log SD as well as means, covariance, fitted quantiles, weights, endpoint mass and objective. Require two resolved grids and a separate adaptive integral or shifted grid for narrow peaks. A pair of grids can miss the same mode.

Propose 0.001 SD for shape-mean movement, 0.001 absolute log SD movement and 0.0001 training SD for readout movement. Recheck the n = 1,000 tail case, hidden-mode example and n = 100,000 stress case. Compare public, R and native densities to independent convolution near both shape bounds. If tolerance fails, refine locally or return an explicit unresolved status. Do not silently clip shape or certify a fit at the cap.

## 4   Repair the sparse approximation before using RHS

### Diagnose the mechanism · V04, V05
Reproduce all 18 archived normalized RHS Laplace–delta attempts, the 26 traced attempts and six RHS_NS stalls. Keep the high-dimensional ridge failures separate. On the strong-signal fixture, increasing the log-scale cap from 20 to 40 moved the local and global modes in opposite directions while their product stayed near 1.115. A larger cap cannot establish a finite optimum.

Start in R/static_beta_prior.R. For global scale κ, local λ and slab variance c², audit the normalized Gaussian precision P = (κλ)⁻² + 1/c². Recompute the contribution [log P − P E(β²)]/2 with each hyperprior and transformation Jacobian. Check gradients, Hessians and the full variational objective by finite differences and low-dimensional integration. Profile along constant κλ and test whether the pathology comes from the target, factorization, bounded optimizer or stale state.

### Implement candidates in order
First enforce finite moments, fresh-factor stopping and an explicit failure class on every route, including refits. Next test joint Gaussian log-scale updates using log κ and log(κλ), with full covariance on small cases and a structured covariance for scale-up. Re-derive the transformed prior and entropy. Compare damped steps using the actual objective. Keep the Laplace proxy labeled. If dependence between slopes and scales still causes collapse, test a noncentered or partially collapsed alternative with the same implied prior. RHS_NS remains a separate model.

### Eligibility for point estimation and intervals
Use starts 0.05, 0.25 and 1, caps 20, 30 and 40, null and strong signals, correlated columns and p above and below n. Compare matched MCMC, Gaussian RHS, RHS_NS and ridge on identical data. Require no silent failures, stable predictions across starts and caps, and held-out noninferiority to the fixed reference within a prespecified margin. Propose a maximum fitted difference of 0.01 training SD on the fixed comparison grid.

For spread, inspect coefficient and forecast SD ratios, quantile gaps and repeated coverage separately. The earlier median coefficient SD ratio was 0.558. Keep uncertainty restricted if it remains biased. If no candidate passes, retain ridge for pilots and qualified MCMC for the RHS reference. Never relabel ridge as the article's RHS model.

## 5   Rebuild uncertainty validation around its target

### Separate four estimands · V03, V08
Report intervals for the conditional quantile, correction coefficient, latent state and future response separately. Define pointwise and simultaneous targets before simulation. In correctly specified proper-prior cases, extend simulation-based calibration to unknown shape and log scale, then sparse priors. Use 100 pilot and 1,000 new confirmation datasets per selected model. Check ranks, chain dependence, thinning sensitivity and simultaneous bin uncertainty. Assess misspecification by repeated sampling.

### Identify why the fifth percentile failed
Repeat the two-group median control and the t₅ tail stress. Cross correct and deliberately thin working scales with known and estimated multipliers. Compare AL-generated and heavy-tailed data at .05, .50 and .95. Increase group size from 47 to 200 and 1,000. Include independent contamination and skewness challenges. This separates sparse tail information, working-scale error and approximation error.

Compare ordinary LDVB, qualified MCMC, paired and stratified bootstrap, and exact integration where available. Normalize exponential weights within the declared sampling unit. Refit scale, shape, shrinkage, correction and ordering on every draw. Pair weights across methods and independently weight disjoint splits. Report failures, effective masses, widths, interval score and both miss directions.

### Dependence and decision rules · V08, V09
For overlapping forecasts compare calendar blocks of 1, 3, 5, 10, 20 and 40 on fixed issued records. Choose block length using development histories only. Separately regenerate trajectories and repeat fitting, reservoir selection and calibration when those sources of variation belong to the target. Recheck seasonality, delays and structural breaks. At stable lead five, ten-origin blocks previously covered only 88.9% at nominal 95%.

Screen with 50 datasets and 99 draws, then 250 and 399. For selected cells use 1,000 fresh datasets with 999 draws. Prespecify 2,500 for precision-critical cells. At 95% coverage propose a ±2 percentage point margin. Require the full confidence interval inside the margin for equivalence. Report inconclusive overlap, account for multiple primary cells and avoid unplanned repeated testing. Include failed datasets in coverage bounds.

## 6   Run the matched scale and correction campaign

### Freeze the primary question · V06, V07
Use independent histories as replicates. Within each history reuse innovations, training size, predictors, reservoir, folds, tuning budget and available information. Cross constant and learned scale with AL and exAL. Keep all raw actions. For learned scale compare a global shift, standardized shift, original-loss-weighted shift and identifiable two-parameter correction. Include corrected AL as a control. Separate known-scale oracles and report training, held-out and cross-fitted corrections at equal total sample size.

Let A, B, C and D denote paired mean losses for constant AL, varying AL, raw varying exAL and corrected varying exAL. Report A−B for scale, B−C for likelihood, C−D for correction and B−D for the primary incremental gain. Include the scale-by-likelihood interaction and a matched corrected-AL contrast. Report a ratio only if the denominator A−D is credibly separated from zero. The earlier 44% fraction was unstable.

### Protect recursive comparisons
Repeat the four article cells with a frozen reservoir first. Treat retraining and reselection as separate sensitivities. Compare one-step transition shifts applied before ordering with shifts to already issued forecasts. Use only released calibration outcomes and reserve a later untouched test period. With 33 origins, a 5% cell expects 1.65 lower-tail events. Use a longer independent calibration prefix or predeclare lead pooling. Require a separate calibration split for a hybrid.

### Design the confirmation before opening test results
Choose the smallest useful gain and the primary family before simulation. Use 1% of total reference loss as a proposed practical margin. Estimate paired variability from pilot histories. For 90% power use N ≈ [(z₁₋α*/₂ + z₀.₉) sΔ / δ]², with multiplicity-adjusted α*, paired SD sΔ and absolute target δ. Refine by simulation for relative margins and rare tails. Freeze confirmation IDs separately.

Report paired simultaneous intervals, total and excess pinball loss, article aCRPS, crossings before ordering, signed hit error, interval score, failures and runtime. Double posterior and path counts to check Monte Carlo sensitivity. Select no winner on an inconclusive interval. Compare QR, feasible weighted QR, Gaussian and Student-t controls with the same information.

## 7   Verify, publish evidence and decide scope

### Engineering · V10, V11
Lock a candidate commit. Run the complete validation.sh full workflow in one fresh environment and repeat the quick workflow from a clean remote clone. Rebuild source, examples, four vignettes and manual. Run R CMD check and all extended tests on Linux, macOS, Windows and R-devel. Explicitly record unavailable platforms. Confirm the 46 legacy interfaces, nine seeded fixtures, old saved fits, S3 dispatch, diagnostics and supported controls. Compare with the 2,830-expectation baseline and explain any removed tests.

Repeat optimized R and C++ comparisons, AddressSanitizer and UBSan, leak checking where supported, seeded restarts and worker parity. Profile n from 100 through 100,000 on the target BLAS. Report wall time, peak memory, ESS per second and accepted refits per second. Count unresolved grids and failure costs in throughput. Require numerical parity before accepting an optimization.

### Decision record for each candidate
For each stage store the exact commit, inputs, seeds, results, uncertainty, first failing fixture, retries, reviewer and disposition. Preserve the prior evidence verifier unchanged. Add a separate candidate verifier so the historical failures need not recur to pass a new study. Rerun all downstream checks affected by any algorithm, action or target change.

Authorize the primary point study only for configurations that passed numerical, stability and article-interface checks. Authorize a posterior or coverage claim only for its validated design and target. Publish a restriction table for failed or untested settings. A new study can proceed without historical caches if it is labeled a fresh replication and uses independently locked selections.

### Handoff to the Q-DESN Codex
Start with stages 1 and 2. Return the dependency map, cache inventory, selection timeline, four-cell parity report, convergence diagnostics and smallest failing examples. Keep the original manuscript, tables, cached estimates and production defaults intact. Coordinate changes to shared likelihoods and priors through the package branch. After the relevant tests pass, run the locked pilot and return paired history-level results before expanding. Keep merging, tagging and promotion as separate decisions.
