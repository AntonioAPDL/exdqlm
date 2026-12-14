# Usage: Rscript uq_coverage.R output-dir datasets replicates cores
# Reuses atomic files only for the same design and parameter settings.
# Use a new output directory for a new package build.
library(exdqlm)
options(exdqlm.scale_backend = "R")
args <- commandArgs(trailingOnly = TRUE)
out <- if (length(args)) args[1] else "uq-study"
M <- if (length(args) > 1L) as.integer(args[2]) else 5L
B <- if (length(args) > 2L) as.integer(args[3]) else 19L
threads <- if (length(args) > 3L) as.integer(args[4]) else 1L
stopifnot(M > 1L, B > 1L, threads >= 1L)
dir.create(out, recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(out,"checkpoints"), showWarnings = FALSE)
tau <- 0.3
x <- seq(-1, 1, length.out = 80)
X <- cbind(1, x)
ix <- c(9, 40, 72)
s <- 1 + 0.5*x
truth <- 1 + 2*x + s*qnorm(tau)
sm <- exal_scale("affine", Z = cbind(x), support = c(-1, 1), bounds = c(-.85, .85), nodes = 24)
design <- list(version = 1L, B = B, X = X, truth = truth, sm = sm, tau = tau, ix = ix)
# Profile weighted check loss over the slope. An optimal vertex slope is
# between the smallest and largest observed pairwise slopes.
qr_at <- function(y, w) {
  intercept <- function(z) {
    j <- order(z)
    z[j[which(cumsum(w[j]) >= tau * sum(w))[1L]]]
  }
  obj <- function(b) {
    z <- y - x*b
    e <- z - intercept(z)
    sum(w * e * (tau - (e < 0)))
  }
  limit <- diff(range(y))/min(diff(x))
  b <- optimize(obj, c(-limit, limit), tol = 1e-9)$minimum
  intercept(y - x*b) + b*x[ix]
}
one <- function(i) {
  file <- file.path(out, "checkpoints", sprintf("rep%04d.rds", i))
  if (file.exists(file)) {
    z <- readRDS(file)
    stopifnot(identical(z$design, design), identical(z$i, i))
    return(z$result)
  }
  set.seed(64000L + i)
  n <- length(x)
  y <- 1 + 2*x + s*rnorm(n)
  # Weight and sample draws precede all estimator-specific RNG use.
  masses <- matrix(rexp(B*n), B, n)
  masses <- masses / (rowSums(masses)/n)
  fit <- function(w,replicate_id) {
    z <- cbind(QR = qr_at(y,w))
    for (al in c(TRUE,FALSE)) {
      # Reuse exactly the same sample, weights and initial values on retry.
      # Point estimates use analytic moments, never the post-fit draw.
      estimate <- function(cap) {
        exalStaticLDVB(y, X, tau, al.ind = al, scale_model = sm, case_weights = w,
                       max_iter = cap, n.samp = 1, verbose = FALSE)
      }
      f <- estimate(500L)
      if (!isTRUE(f$converged)) {
        f <- estimate(3000L)
        cat("Extended fit",i,"replicate",replicate_id,"AL",al,
            "iterations",f$iter,"change",f$diagnostics$change,"\n")
      }
      if (!isTRUE(f$converged)) stop("Nonconverged refit at data set ",i)
      # Reuse this converged fit for each deterministic calibration rule.
      m <- c("raw","standardized","risk")
      vals <- vapply(m, function(k) predict(exal_calibrate(f, k))$corrected[ix], numeric(3))
      colnames(vals) <- paste(if (al) "AL" else "exAL", m)
      z <- cbind(z, vals)
    }
    z
  }
  point <- fit(rep(1, n),0L)
  estimate <- vapply(seq_len(B), function(j) c(fit(masses[j,],j)), numeric(length(point)))
  bounds <- t(apply(estimate, 1L, quantile, c(.05, .95), type = 7))
  result <- do.call(rbind, lapply(c("percentile","basic"), function(kind) {
    lim <- if (kind == "basic") 2*c(point) - bounds[,2:1] else bounds
    target <- rep(truth[ix], ncol(point))
    data.frame(dataset = i, method = rep(colnames(point), each = length(ix)), x = rep(x[ix],ncol(point)),
               kind = kind, error = c(point) - target, width = lim[,2] - lim[,1],
               cover = (lim[,1] <= target & target <= lim[,2]))
  }))
  saveRDS(list(design=design, i=i, result=result), paste0(file,".tmp"))
  stopifnot(file.rename(paste0(file,".tmp"), file))
  result
}
# Place pending jobs first so restarting cannot funnel all misses into a
# single worker. Each data set has its own seed and therefore fixed masses.
ids <- seq_len(M)
done <- file.exists(file.path(out, "checkpoints", sprintf("rep%04d.rds",ids)))
ids <- ids[order(done)]
ans <- if (.Platform$OS.type == "windows") lapply(ids, one) else
  parallel::mclapply(ids, one, mc.cores = threads, mc.set.seed = FALSE)
ans <- ans[order(ids)]
stopifnot(all(vapply(ans, is.data.frame, logical(1))))
d <- do.call(rbind, ans)
g <- aggregate(cbind(error, width, cover) ~ method + x + kind, d, mean)
g$coverage_mcse <- sqrt(g$cover*(1-g$cover)/M)
write.csv(d,file.path(out,"raw.csv"),row.names=FALSE)
write.csv(g,file.path(out,"summary.csv"),row.names=FALSE)
print(g)
print(sessionInfo())
