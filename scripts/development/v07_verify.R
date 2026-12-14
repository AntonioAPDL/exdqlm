# Rscript scripts/development/v07_verify.R OUT
# OUT must contain original results.csv and the new verification/ checkpoints.
base <- commandArgs(TRUE)[1]
out <- file.path(base,"verification")
save_csv <- function(x,nm) write.csv(x,file.path(out,paste0(nm,".csv")),row.names=FALSE)
primary <- read.csv(file.path(base,"results.csv"))
old <- subset(primary,panel=="repeat" & grepl("^(AL|exAL)_log_",method))
raw <- do.call(rbind,lapply(list.files(out,"^unit_.*[.]rds$",full.names=TRUE),readRDS))
save_csv(raw,"replicates")
parity <- merge(old,raw,by=c("id","p","method","seed"))
stopifnot(nrow(parity)==1008,nrow(raw)==1152,all(raw$status=="ok"),all(old$status=="ok"))
fields <- c("loss","excess","bias","mse","hit","abs_pp","left","right","cross_prev")
check <- do.call(rbind,lapply(fields,function(k) {
 u <- parity[[paste0(k,".x")]]; v <- parity[[paste0(k,".y")]]
 stopifnot(identical(is.na(u),is.na(v)))
 data.frame(field=k,n=sum(is.finite(u)),max_error=max(abs(u-v),na.rm=TRUE))
}))
save_csv(check,"parity")
print(check)
defs <- rbind(
 c("scale","AL_constant_train_raw","AL_log_train_raw"),
 c("likelihood","AL_log_train_raw","exAL_log_train_raw"),
 c("shift","exAL_log_train_raw","exAL_log_train_standardized"),
 c("net_exAL","AL_log_train_raw","exAL_log_train_standardized"),
 c("total","AL_constant_train_raw","exAL_log_train_standardized"))
calc <- function(x,p) {
  do.call(rbind,lapply(seq_len(nrow(defs)),function(i){
    avg <- function(k,d) {
      v <- x[x$method==k,]
      tapply(v[[d]],v$id,mean)
    }
    a <- avg(defs[i,2],"loss"); b <- avg(defs[i,3],"loss")
    delta <- a-b; n <- length(a); se <- sd(delta)/sqrt(n)
    margin <- qt(.975,n-1)*se
    adj <- qt(1-.025/(5*4),n-1)*se
    data.frame(level=p,step=defs[i,1],before=defs[i,2],after=defs[i,3],n=n,
      loss_before=mean(a),loss_after=mean(b),excess_before=mean(avg(defs[i,2],"excess")),
      excess_after=mean(avg(defs[i,3],"excess")),improvement=mean(delta),mcse=se,
      lo=mean(delta)-margin,hi=mean(delta)+margin,sim_lo=mean(delta)-adj,sim_hi=mean(delta)+adj,
      lower_fraction=mean(delta>0))
  }))
}
ans <- rbind(calc(raw,"all"),do.call(rbind,lapply(sort(unique(raw$p)),function(p)
  calc(raw[raw$p==p,],as.character(p)))))
save_csv(ans,"decomposition")
print(ans[,c("level","step","improvement","lo","hi")])
stopifnot(all(check$max_error<1e-8))
