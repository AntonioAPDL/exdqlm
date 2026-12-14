# Rscript compare.R V05_path [subfolder]
a <- commandArgs(TRUE)
d <- a[1]
e <- if(length(a)>1L) file.path(d,a[2]) else d
reference <- read.csv(file.path(e,"matched_mcmc.csv"))
r <- subset(read.csv(file.path(d,"results.csv")),scenario==1 & prior %in% c("gaussian","laplace_delta") & cap==40)
k <- paste0("beta",1:10)
m <- reference[match(k,reference$variable),]
out <- do.call(rbind,lapply(seq_len(nrow(r)),function(i) {
  z <- tail(read.csv(file.path(d,sprintf("trace%02d.csv",r$id[i]))),1)
  b <- as.numeric(z[k])
  sd <- sqrt(as.numeric(z[paste0("beta_var",1:10)]))
  data.frame(fit_id=r$id[i],approximation=r$prior[i],admissible=r$stopped[i],
    start=r$start[i],coefficient=k,mean_vb=b,mean_mc=m$mean,sd_vb=sd,sd_mc=m$sd,
    mean_difference_sd=(b-m$mean)/m$sd,sd_ratio=sd/m$sd,
    mcse=m$mean_mcse,mc_pass=m$pass)
}))
write.csv(out,file.path(e,"vs_reference.csv"),row.names=FALSE)
print(subset(out, fit_id %in% c(4L,16L) & coefficient %in% c("beta2","beta3","beta5")))
print(aggregate(cbind(mean_difference_sd=abs(mean_difference_sd),sd_ratio)~fit_id,out,median))
print(subset(reference,variable %in% c("tau","log_tau")))
cat("Largest Rhat",max(reference$rank_rhat),"minimum ESS",min(reference$bulk_ess),
  "minimum tail ESS",min(reference$tail_ess),"max relative MCSE",max(reference$mean_mcse/reference$sd),
  "entries passing",sum(reference$pass),"/",nrow(reference),"\n")
