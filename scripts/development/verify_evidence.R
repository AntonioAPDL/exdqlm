# Verify the locked December 2026 evidence archive. Its statistical failures
# are part of the record. Passing this check confirms the reported outcomes.
root <- commandArgs(TRUE)[1]
read <- function(p) read.csv(file.path(root,p))
test <- function(s,...) {
  stopifnot(...)
  cat("Verified",s,"\n")
}
id <- read("V01/identities.csv")
test("reductions",nrow(id)==4,max(id$max_abs_error)<1e-10)
a <- read("V02/optimized/distribution.csv")
b <- read("V02/optimized/convolution.csv")
test("numerical grid",nrow(a)==49,nrow(b)==147,max(a$abs_mass)<1e-8,max(a$inverse)<1e-8,
     max(a$kernel_vs_R)<1e-9,max(abs(a$max_sampling_z))<6,
     max(abs(b[grep("_error$",names(b))]))<1e-10)
a <- read("V03/optimized/reference.csv")
test("MCMC references",nrow(a)==24,all(a$precision),max(abs(a$z))<5,
     identical(a,read("V03/reference.csv")))
a <- read("V04/refcheck.csv")
b <- read("V04/elbo.csv")
c1 <- read("V04/sparse_elbo.csv")
test("objective and grid checks", nrow(b)==32,nrow(c1)==24,max(abs(b$gap))<1e-8,
     max(abs(c1$gap))<1e-6,all(a$converged),max(abs(a$log_sd_gap))<1e-5,
     max(abs(a$max_readout_gap_vs768))<1e-6)
a <- read("V05/extended/matched_mcmc.csv")
b <- read("V05/results.csv")
c1 <- rbind(read("V05/replay.csv"),read("V05/replay_successes.csv"))
test("sparse restriction and matched chain", nrow(a)==17,all(a$pass),nrow(b)==26,
     sum(b$prior=="laplace_delta" & !b$stopped)==11,
     sum(c1$prior=="rhs" & c1$updated_collapse)==14,
     all(b$collapse[b$id%in%c(16,24,25,26)]))
a <- read("V06/results.csv")
b <- subset(read("V06/verification/decomposition.csv"),level=="all")
r <- subset(read("V06/paired.csv"),method=="exAL_log_train_standardized")
test("paired estimators",nrow(a)==8008,all(is.finite(a$loss)),all(a$success==1),
     all(b$n==12),nrow(b)==5,abs(sum(b$improvement[1:3])-b$improvement[5])<1e-12,
     nrow(r)==1,abs(r$difference+b$improvement[4])<1e-12,r$lower<0,r$upper>0)
a <- subset(read("V08/coverage.csv"),method=="vb_stratified" & level==.95 & !simultaneous)
b <- read("V08/joint/summary.csv")
test("coverage and refit diagnostics",nrow(a)==4,all(a$n==2500),
     max(abs(sort(a$coverage)-c(.872,.894,.9444,.9452)))<1e-10,
     sum(b$checked)==139,sum(!b$ok)==1,max(b$max_prediction_error,na.rm=TRUE)<1e-10)
for(f in c("AL","exAL")) for(s in c("1","2","bins")) {
  p <- paste0(f,"_",s,".csv")
  stopifnot(identical(read(paste0("V08/",p)),read(paste0("V08/optimized/",p))))
}
a <- read("V09/issued.csv")
b <- subset(read("V09/calendar.csv"),scenario=="stationary" & lead==5 & L%in%c(1,10))
test("dynamic replay and calendar shortfall",nrow(a)==2400,all(a$ok),
     identical(a,read("V09/optimized/issued.csv")),all(b$cover_avg==c(.731,.889)),
     max(read("V09/dense.csv")$max_error)<1e-9)
a <- read("V10/resume.csv")
test("worker and restart parity", nrow(a)==5,all(a$identical_to_serial),all(a$rng_restored))
a <- read("V11/api.csv")
test("API and built package",nrow(a)==46,all(a$kept),all(a$prefix),
     any(grepl("^Status: OK",readLines(file.path(root,"V11/check.log")))))
numbers <- function(path) {
  lines <- readLines(file.path(root,path))
  x <- tail(grep("^ *( *[0-9]+ +){4}[0-9]+ *$",lines,value=TRUE),1)
  z <- scan(text=x,quiet=TRUE)
  stopifnot(length(z)==5,all(z[1:4]==0))
  z[5]
}
test("extended suites",sum(vapply(sprintf("V11/test%d.log",0:4),numbers,numeric(1)))==2830,
     numbers("V10/final_sanitizers.log")==560)
a <- read("DESN/optimized/forecast_parity.csv")
b <- read("DESN/replay.csv")
test("archived article operator",nrow(a)==2,all(a$rows==140),max(a$by_draw)<1e-10,
     nrow(b)==50,all(b$global_error==0),all(b$regime_error==0))
a <- read("recursive/diagnostics.csv")
b <- read("recursive/histories.csv")
test("independent readout pilot",nrow(a)==168,all(a$ok),nrow(b)==216,
     all(is.finite(b$corrected_loss)))
cat("Evidence is consistent. Sparse, nominal coverage and article replication restrictions remain.\n")
