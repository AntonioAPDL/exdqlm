# Run after v08_regression.R initial and extension batches for each scenario.
root <- commandArgs(TRUE)[1]
split_df <- function(d,keys)split(d,interaction(d[keys],drop=TRUE))
scenario <- function(name){
   path <- file.path(root,c(name,paste0(name,"_extension")))
   read_both <- function(file)do.call(rbind,lapply(path,function(p)read.csv(file.path(p,file))))
   fits <- read_both("fits.csv")
   raw <- read_both("intervals.csv.gz")
   stopifnot(!anyDuplicated(fits[c("seed","group")]),nrow(fits)==5000,
             all(fits$id %in% 1:2500),all(is.finite(fits$vb)),
             all(is.finite(raw$width)),all(raw$upper>raw$lower),
             !anyDuplicated(raw[c("id","method","level","group","simultaneous")]),
             all(raw$covered[raw$target=="coefficient"]==
                    (raw$truth>=raw$lower & raw$truth<=raw$upper)[raw$target=="coefficient"]))
   fit_info <- do.call(rbind,lapply(split(fits,fits$group),function(d) {
     data.frame(scenario=name,group=d$group[1],ess_pairs=mean(d$ess_pairs),
       ess_stratified=mean(d$ess_stratified),max_sweeps=max(d$maxit),complete=nrow(d))
   }))
   poly <- raw[raw$target=="coefficient",]
   tab <- do.call(rbind,lapply(split_df(poly,c("method","group","level","simultaneous")),function(d){
     n <- nrow(d);stopifnot(n==2500)
     joint <- d$simultaneous[1]
     hit <- if(joint)d$joint else d$covered
     ci <- binom.test(sum(hit),n)$conf.int
     target <- d$level[1]
     ans <- if(ci[1]>target-.02 && ci[2]<target+.02)"within" else if(ci[2]<target-.02)"under" else if(ci[1]>target+.02)"over" else "inconclusive"
     data.frame(scenario=name,method=d$method[1],group=d$group[1],level=target,
       simultaneous=joint,n,cover_n=sum(hit),coverage=mean(hit),mcse=sd(hit)/sqrt(n),
       lower=ci[1],upper=ci[2],vs_2pp=ans,mean_width=mean(d$width),
       point_score=if(joint) NA_real_ else mean(d$score),
       initial=mean(hit[d$id<=1000]),extension=mean(hit[d$id>1000]))
   }))
   paired <- do.call(rbind,lapply(split_df(subset(poly,!simultaneous),c("group","level")),function(d) {
     base <- subset(d,method=="LDVB"); stopifnot(nrow(base)==2500L)
     do.call(rbind,lapply(split_df(subset(d,method!="LDVB"),"method"),function(w){
        d0 <- base[match(w$id,base$id),]
        one <- function(u)c(diff=mean(u),mcse=sd(u)/sqrt(length(u)))
        data.frame(scenario=name,method=w$method[1],group=w$group[1],level=w$level[1],
          metric=c("coverage","width","interval_score"),
          rbind(one(w$covered-d0$covered),one(w$width-d0$width),one(w$score-d0$score)))
     }))
   }))
   list(coverage=tab,paired_minus_LDVB=paired,diagnostics=fit_info)
}
z <- lapply(c("median_AL","tail_t5"),scenario)
for(k in names(z[[1]])) {
 d <- do.call(rbind,lapply(z,"[[",k))
 write.csv(d,file.path(root,paste0(k,".csv")),row.names=FALSE)
}
