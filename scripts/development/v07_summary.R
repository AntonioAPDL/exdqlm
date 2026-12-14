# Run after both V06 screens.
out <- commandArgs(TRUE)[1]
dest <- function(s)file.path(out,paste0(s,".csv"))
write <- function(x,s)write.csv(x,dest(s),row.names=FALSE)
config <- read.csv(dest("manifest"))
z <- do.call(rbind,lapply(list.files(out,"^(unit|controls)_.*[.]rds$",full.names=TRUE),readRDS))
key <- c("panel","law","link","n","id")
stopifnot(!anyDuplicated(z[c(key,"p","method")]),
          nrow(unique(z[key]))==nrow(config),all(z$excess[z$status=="ok"]>=-1e-8))
z$family <- ifelse(z$method=="oracleQR","known_scale",
              ifelse(z$method%in%c("spline","forest"),"nonlinear","feasible_parametric"))
z$attempted <- 1; z$success <- as.numeric(z$status=="ok")
write(z,"results")
write(aggregate(cbind(attempted,success)~panel+n+family+method,z,sum),"denominators")
x <- subset(z,panel=="factorial")
stopifnot(all(table(x$law,x$link,x$p)>0))
common <- names(which(table(x$method)==35*7))
pool <- subset(x,method%in%common)
keys <- interaction(pool$law,pool$link,pool$p,drop=TRUE)
ok <- ave(pool$success,keys,FUN=min)==1
summ <- aggregate(cbind(excess,loss,mse,bias,hit,abs_pp,seconds)~family+method,pool[ok,],mean)
summ$common_cells <- sum(ok)/length(common)
summ$scheduled_cells <- 35*7
write(summ[order(summ$family,summ$excess),],"factorial_description")
cross <- aggregate(cbind(cross_prev,attempted)~family+method,subset(pool,ok),
                   function(x)c(mean=mean(x),n=length(x)))
write(cross,"crossing")
# Pair each contrast on complete 3-level IDs. Simultaneous intervals over
# both relative decision boundaries and the absolute difference in mean loss.
z <- subset(z,panel=="repeat" & grepl("^(AL|exAL)_log_",method))
stopifnot(all(table(z$method,z$id)==3),length(unique(z$method))==28)
ref <- "AL_log_train_raw"
vec <- function(method) {
  pair <- z[z$method==method,]
  tapply(pair$loss,pair$id,mean)
}
base <- vec(ref)
methods <- setdiff(unique(z$method),ref)
ans <- do.call(rbind,lapply(methods,function(m) {
  value <- vec(m)
  use <- is.finite(value)&is.finite(base)
  a <- value[use]; b <- base[use]
  delta <- a-b; n <- length(delta)
  q <- if(n>1) qt(1-.025/(3*length(methods)),n-1) else NA_real_
  se <- function(x) sd(x)/sqrt(n)
  lower <- mean(delta)-q*se(delta); upper <- mean(delta)+q*se(delta)
  bottom <- a-.99*b; top <- a-1.01*b
  l99 <- mean(bottom)-q*se(bottom); u99 <- mean(bottom)+q*se(bottom)
  l101 <- mean(top)-q*se(top); u101 <- mean(top)+q*se(top)
  verdict <- if(n<2)"insufficient" else if(u99<0)"lower" else if(l101>0)"higher" else
    if(l99>=0 && u101<=0)"within_margin" else "unresolved"
  data.frame(method=m,reference=ref,n,scheduled=length(value),loss=mean(a),ref_loss=mean(b),
    difference=mean(delta),mcse=se(delta),lower,upper,pct=100*mean(delta)/mean(b),
    l99,u99,l101,u101,verdict)
}))
write(ans,"paired")
print(ans[c("method","n","difference","lower","upper","verdict")],row.names=FALSE)
