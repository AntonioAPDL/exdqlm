# Rscript rank.R results.csv destination
# Scores relative to oracle test pinball. Subtraction cancels from all paired gaps.
args <- commandArgs(TRUE)
d <- read.csv(args[1],stringsAsFactors=FALSE)
dir.create(args[2],recursive=TRUE,showWarnings=FALSE)
write <- function(x,name) write.csv(x,file.path(args[2],paste0(name,".csv")),row.names=FALSE)
stopifnot(!anyDuplicated(d[c("law","p","rep","method")]),all(is.finite(d$excess)))
if(any(d$law=="normal_affine"))
  write(aggregate(cbind(excess,mse,bias,hit)~method,d[d$law=="normal_affine",],mean),"affine_panel")
d <- d[!grepl("_(affine|oracle)_",d$method),]
stopifnot(all(table(d$method,d$law,d$p,d$rep)==1))
d$hit_error <- d$hit-d$p
d$check <- d$excess+d$oracle_score
d$conditional_error <- (abs(d$hit_left-d$p)+abs(d$hit_right-d$p))/2
rankset <- function(z,label) {
  # Equal-weight average over scenarios and levels within a replicate.
  a <- aggregate(cbind(excess,mse,hit_error,conditional_error,check)~rep+method,z,mean)
  scores <- xtabs(excess~rep+method,a)
  k <- ncol(scores)
  n <- nrow(scores)
  win <- which.min(colMeans(scores))
  delta <- sweep(as.matrix(scores),1,scores[,win],"-")
  se <- apply(delta,2,sd)/sqrt(n)
  # Simultaneous across all pairs within this panel, no cross-panel claim.
  t <- qt(1-.025/choose(k,2),df=n-1)
  g <- aggregate(cbind(excess,mse,hit_error,conditional_error,check)~method,a,mean)
  stopifnot(identical(g$method,colnames(scores)))
  g$gap <- colMeans(delta)
  g$se <- se
  g$lo <- g$gap-t*se
  g$hi <- g$gap+t*se
  g$panel <- label
  g$replicates <- n
  g[order(g$excess),]
}
by <- function(key) do.call(rbind,lapply(unique(key),function(k) rankset(d[key==k,],k)))
g <- rankset(d,"overall")
write(g,"ranking")
write(by(d$p),"levels")
write(by(d$law),"laws")
write(by(paste(d$law,d$p)),"cells")
if("normal_flat"%in%d$law) {
write(rankset(subset(d,law!="normal_flat"),"heteroskedastic"),"heteroskedastic")
write(rankset(subset(d,law %in% c("exAL_log","AL_log","normal_log","t4_log","skew_switch","lognormal")),
              "linear truth and log scale"),"matched")
}
print(g[,c("method","excess","mse","gap","se","lo")],digits=4,row.names=FALSE)
print(subset(by(d$law),gap==0,select=c(panel,method,excess)),row.names=FALSE)
