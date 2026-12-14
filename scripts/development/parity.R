args <- commandArgs(TRUE)
x <- read.csv(args[1]); y <- read.csv(args[2])
k <- c("rep","law","p","method")
z <- merge(x,y,by=k)
stopifnot(nrow(z)==nrow(y),max(abs(z$oracle_score.x-z$oracle_score.y))<1e-12)
z$gap <- z$excess.y-z$excess.x
z$abs_gap <- abs(z$gap)
z$abs_mse_gap <- abs(z$mse.x-z$mse.y)
a <- aggregate(cbind(gap,abs_gap,abs_mse_gap)~method,z,mean)
a$max_gap <- aggregate(abs_gap~method,z,max)$abs_gap
write.csv(a,args[3],row.names=FALSE)
print(a[order(-a$max_gap),],digits=4,row.names=FALSE)
