# exdqlm simulation workflow

This checkout contains the R package and development studies. The installed package omits scripts and private research inputs. Keep the December 2026 handoff evidence alongside the checkout. The package code for this revision is e5d7d20. Subsequent study scripts do not alter package installation.

## Reproduction on Linux

Use R 4.5 with package dependencies, testthat, digest, quantreg, coda, Rcpp, RcppEigen and complete Boost headers, a compatible C++ toolchain, and Python 3 with SciPy and mpmath. Enable vignettes and a TeX distribution for the manual when building a source release. Use a fresh user R library. From the package root run

```bash
export R_LIBS_USER="$(mktemp -d):${R_LIBS_USER:-}"
R CMD INSTALL --preclean --install-tests .
evidence=/path/to/evidence
Rscript scripts/development/verify_evidence.R "$evidence"
bash scripts/development/validation.sh /new/output/quick "$evidence" quick 2
bash scripts/development/validation.sh /new/output/study "$evidence" full 4
```

The verifier reads the supplied locked evidence and checks recorded failures as well as successes. The quick command runs the baseline API comparisons, four reductions, numerical grid and convolution, high-order integration, checkpoint interruption, archived and pinned operator replays and the known-quantile example. The full command repeats these checks, adds the test suite, independent numerical studies, refits, dynamic benchmarks, profiles and fresh recursive pilot. The branches of the full command were exercised as individual jobs, with separate R processes and input fixtures. Leave the supplied evidence unchanged. Numeric results may change with R, math libraries, compiler and platform. Timing measurements depend on system load. The development runner never pushes, merges or changes package options in an existing R session.

## Study boundaries

* V01–V04 define the statistical targets and numerical tests. Consult v01_targets.md before changing priors or likelihoods. Use grid diagnostics and higher-order comparisons, including posterior spreads. A stable fitted mean alone is insufficient. The V03 and V08 rank checks use fixed shape.
* V05 tracks all attempts. Normalized RHS with Laplace–delta updates fails the archived panel. Gaussian RHS still needs multi-start and interval checks. Do not select starting values on test outcomes. RHS_NS has a distinct hyperparameter target. Ridge is the working control.
* V06–V07 use a fresh static screen and paired repetitions. Read v06_protocol.md before looking at model scores. The additional constant-scale comparison is exploratory. The primary repeated contrast is in V06/paired.csv. The descriptive decomposition is in V06/verification/decomposition.csv. The simulator is a design-specific comparison, with no general ordering of estimators.
* V08 uses weighted refits and a separate binary-regression validation solver. Read v08_protocol.txt for the expansion decision. The joint pilot verifies estimated-shape/scale calls only. Interval coverage requires its own repeated simulation by target.
* V09 separates fixed-evolution Gaussian conditioning, calendar-weight uncertainty conditional on issued records, and rolling estimation under delayed observations. Keep independent histories as the unit for Monte Carlo errors.
* V10 profiles two backends and exercises restart. Rebuilding with sanitizers is a separate compiler step. The ordered high-resolution profile checks the three large cases flagged in the 48-node timings.
* V11 separates an archived four-cell article comparison from independent ridge readouts on the toy recursion. v11_desn.R validates the pinned blobs and can ingest a completed series from the article. See DESN/README.md in the evidence. v11_protocol.md describes the independent pilot. Require original draw caches and source configuration for full historical replication. No existing article results should be replaced from this pilot.

The [R004 correction plan](CORRECTION_PLAN.md) sets the order of the remaining package and Q-DESN checks and the decisions needed before confirmation.
