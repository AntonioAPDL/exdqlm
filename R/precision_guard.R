# Preserve successful factorizations. Only repair roundoff-sized defects,
# and keep the original matrix scale in the diagnostic record.
.readout_chol <- function(A, legacy = TRUE) {
  if (!is.matrix(A) || !nrow(A) || nrow(A) != ncol(A) || any(!is.finite(A)))
    stop("Invalid readout precision")
  U <- tryCatch(chol(A), error = function(e) NULL)
  if (!is.null(U)) return(list(U=U))
  s <- max(abs(A))
  if (s == 0 || any(diag(A) <= 0) || max(abs(A-t(A))) > 1e-10*s)
    stop("Invalid readout precision after Cholesky failure")
  S <- A/2 + t(A)/2
  for (delta in unique(c(if (legacy && 1e-10 <= 1e-10*s) 1e-10,
                          s*c(8*.Machine$double.eps, 1e-14, 1e-12, 1e-10)))) {
    U <- tryCatch(chol(S + diag(delta,nrow(A))), error=function(e) NULL)
    if (!is.null(U))
      return(list(U=U, repair=c(scale=s, jitter=delta, relative=delta/s)))
  }
  stop("Readout precision is indefinite beyond the repair limit")
}
