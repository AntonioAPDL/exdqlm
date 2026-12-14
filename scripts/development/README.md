# Local validation of scale models

Use the development version installed with its tests in a dedicated R library. The runner checks the version, and each child session inherits the library paths. Supply a new output directory for each build. These scripts are excluded from the package distribution and add no imports to the public package.

```bash
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 MKL_NUM_THREADS=1
Rscript scripts/development/run_all.R --out=results/quick --mode=quick --workers=2
```

Use a working Rcpp build chain, quantreg, testthat and the development package dependencies. Use one worker where process forking is unavailable. Package builds and checks also use knitr, rmarkdown and Pandoc. Run the quick example first. R scripts throw errors on unmet preconditions. Inspect each child log and the diagnostic columns in every CSV. Some experiments are designed to reveal statistical failures even though their software tests complete successfully.

| Mode | Independent replicates per primary law and level | Other work |
|---|---:|---|
| quick | 2 | New scale tests, short diagnostics and integration checks |
| standard | 12 | All installed tests with developer skips disabled, standard numerical and coverage studies, split and backend sensitivity |
| extended | 60 | Same standard studies plus the full primary and constant-scale panels, 15 split replicates per cell and an MCMC execution screen |

The full scalar benchmark has 1,000 samples and 999 bootstrap replicates in both longer modes. The affine bootstrap has 80 samples and 99 refits per method and sample. A longer sparse stress test is available separately via `shrinkage.R output extended 2 cpp`. Timing and stochastic results can vary across systems.

## Reading the results

- The primary score is mean held-out pinball loss minus loss at the known conditional quantile. Negative observed differences from truth can occur in finite test samples. Pair estimators on the same law, level and replicate.
- `competition/combined.csv` contains the initial grid. Use the rankings in `competition/refined` after adaptive reruns for flagged models. When no flags occur these two rankings coincide. `refined/replacements.csv` lists changed fits when they exist. Full coverage of the matched grid is checked by the ranking script.
- `competition/flat` keeps the six matched data-law labels as keys. Every generating multiplier there equals one, including labels ending in _log. `competition/paired_scales.csv` gives within-sample contrasts, including the change in the contrast under the switch in dispersion. Gap is first estimator minus second. A positive interaction means the first estimator loses relative ground when scale varies.
- `rank.R` uses Bonferroni intervals over all method pairs within one panel. `contrasts.R` and `scales.R` give pointwise paired Monte Carlo intervals. No adjustment across panels is implied. Keep the simulation settings fixed when interpreting results.
- Direct calls to `competition.R` accept output, replication count, worker count, starting replicate, nodes, backend, mode and (repair mode only) original CSV. The mode is one of regular, controls, repair, flat, split or mcmc. Reuse checkpoints only for an identical script, build and experiment. Both regular and split use fresh held-out outcomes for scoring. The isolated affine and known-multiplier fits are excluded from the common ranking.
- The extra MCMC screen tests execution. Consult the independent chain diagnostics before drawing posterior conclusions. Review collapse, node resolution, effective sample sizes and convergence even if every test passes.
- `api.R record baseline.rds` and `legacy.R write draws.rds` run on the installed main version in separate processes. Run `api.R compare baseline.rds formals.csv` and `legacy.R compare draws.rds` using the development library. The latter requires exactly matching floating point and RNG behavior.

## Q-DESN simulation checks

Use the installed package in an isolated library. Run from the checkout.

    Rscript scripts/development/desn_replay.R frozen.csv.gz replay.csv
    Rscript scripts/development/desn_pilot.R pilot_ldvb LDVB
    Rscript scripts/development/desn_pilot.R pilot_mcmc MCMC

The replay input is in the private validation kit. Each of 50 independent
series has 1,000 calibration residuals e with regime hc and 1,000 later
outcomes y with regime h. The archived forecasts are raw, glob and two.
Do not infer that calibration and test rows share a timestamp. Their columns
are paired only for storage. Neither calibration nor scoring refits a model.

The pilot uses the same 520 simulated observations and 128 uniforms per lead
and origin for both fits. A two-layer fixed reservoir supplies predictors to
independent ridge readouts, with a predictable log-scale covariate. Inputs
through t only create the state for t+1. Training ends at 300. Calibration
origins 300–429 precede the cutoff at 439. Test origins are 440–515.
The one-step variants change transitions before ordering and interpolation.
The output variants correct pooled response quantiles after recursion.
The two estimands need not agree. Compare final corrected values by actual
lead. Inside variants report the output of their own modified simulator in
raw_q. Use the separate raw variant for the unmodified comparison.

This exercises the interface, not a posterior predictive simulator. It uses
plug-in coefficients, five levels with clipped tails, and short MCMC runs.
Do not use the fixture for method ranking, interval coverage or replication
of the article. The external engine must retain the actual fitted reservoir,
path counts and dependence, training transforms and tail extrapolation.
Use an engine-specific process to export forecasts if package names collide.
Never use a posterior quantile array as future responses. For a pooled
mixture with unequal path counts per draw, assign equal total mass per draw
or resimulate balanced counts before using exal_path_quantiles.

## December simulation validation

See [VALIDATION.md](VALIDATION.md) for the V01–V11 execution commands, evidence checks and limits on interpretation. The [target ledger](v01_targets.md) documents the dispatch and likelihood for each model.

## R006 qualification

Start with R006_MIGRATION.md and R006_FIT_ACTIONS.csv. The R006 implementation
pin supersedes the earlier handoff for new runs. No public signatures changed
from R005. Do not use the older claims of exact legacy RNG parity for R006.
The GIG change affects the random stream. The original strict comparison remains
available. The updated validation runner separately checks the common
deterministic outputs and the exact seeded rerun within the new build.
Run each of the following from a fresh evidence directory with an installed
package. These are independent regression equivalents, not copies of an older
maintainer suite.

    Rscript /path/to/scripts/development/check_patch_equivalent.R
    Rscript /path/to/scripts/development/check_vb_equivalent.R
    Rscript /path/to/scripts/development/routes.R
    Rscript /path/to/scripts/development/article_smoke.R

The fixed-coordinate and GIG fixes, ISVB determinant, covariance orientation and
global MH proposal changes are correctness repairs. Prior changes, calibration,
varying scale and weighted refits are optional research choices. Keep raw outputs.
