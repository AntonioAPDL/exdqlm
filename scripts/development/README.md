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
