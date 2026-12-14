# Run after confirm_scalar.R on its output directory. This is an independent
# closed-form posterior comparator for the median AL, sigma=.5 and N(0,4) prior.
dest <- commandArgs(TRUE)[1]
read_tab <- function(name) read.csv(file.path(dest,paste0(name,".csv")))
save_tab <- function(x,name) write.csv(x,file.path(dest,paste0(name,".csv")),row.names=FALSE)
d <- read_tab("design")
stopifnot(nrow(d)==1L,d$scale==.5)
raw <- subset(read_tab("intervals"),method=="vb_paired")
stopifnot(identical(raw$sample,seq_len(d$M)))
logadd <- function(a,b) pmax(a,b)+log1p(exp(-abs(a-b)))
exact <- function(y,check=FALSE) {
  n <- length(y)
  cut <- c(-Inf,sort(y),Inf)
  # j observations below beta. Log likelihood excluding constants is
  # (n-2j)*beta + 2*cumsum(y)[j]. Completing the square gives N(4a,4).
  a <- n-2*(0:n)
  mu <- 4*a
  lo <- (head(cut,-1)-mu)/2
  hi <- (tail(cut,-1)-mu)/2
  right <- lo>0
  # Use lower tail if the interval is left of the mean or straddles it.
  # pnorm() does not vectorize lower.tail, so reflect right-tail intervals.
  left <- ifelse(right,-hi,lo)
  upper <- ifelse(right,-lo,hi)
  A <- pnorm(left,log.p=TRUE)
  H <- pnorm(upper,log.p=TRUE)
  log_mass <- H+log(-expm1(A-H))
  l <- 2*c(0,cumsum(sort(y)))+2*a^2+log_mass
  mass <- exp(l-max(l))
  mass <- mass/sum(mass)
  mean_i <- mu+2*(exp(dnorm(lo,log=TRUE)-log_mass)-exp(dnorm(hi,log=TRUE)-log_mass))
  m <- sum(mass*mean_i)
  quant <- function(p) {
    j <- which(cumsum(mass)>=p)[1]
    frac <- (p-sum(mass[seq_len(j-1)]))/mass[j]
    if(right[j]) frac <- 1-frac
    q <- qnorm(logadd(log1p(-frac)+A[j],log(frac)+H[j]),log.p=TRUE)
    mu[j]+if(right[j]) -2*q else 2*q
  }
  q <- vapply(c(.05,.95),quant,numeric(1))
  stopifnot(is.finite(m),all(is.finite(q)),q[1]<q[2])
  if(check) {
    # Cross-check directly against adaptive integrations split at the kinks.
    kernel <- function(b) -sum(abs(y-b))-b^2/8
    ref <- kernel(median(y))
    area <- function(u=Inf,power=0L) {
      knots <- c(-Inf,y[y<u],u)
      integrand <- function(b) vapply(b,function(t) t^power*exp(kernel(t)-ref),numeric(1))
      sum(mapply(function(x,z) integrate(integrand,x,z,rel.tol=1e-9,abs.tol=1e-13)$value,
                 head(knots,-1),tail(knots,-1)))
    }
    Z <- area()
    stopifnot(abs(area(power=1L)/Z-m)<1e-8,
              max(abs(vapply(q,area,numeric(1))/Z-c(.05,.95)))<1e-8)
  }
  c(mean=m,lower=q[1],upper=q[2])
}
RNGkind("Mersenne-Twister","Inversion","Rejection")
a <- t(vapply(seq_len(d$M),function(i) {
  set.seed(d$seed_offset+i)
  y <- sort(d$truth+rexp(d$n)-rexp(d$n))
  exact(y,check=i<=10)
},numeric(3)))
coverage <- a[,2]<=d$truth & d$truth<=a[,3]
z <- data.frame(sample=seq_len(d$M),a,covered=coverage,width=a[,3]-a[,2])
save_tab(z,"posterior")
p <- mean(coverage)
diff <- raw$estimate-a[,1]
tab <- data.frame(coverage=p,mcse=sqrt(p*(1-p)/d$M),mean_width=mean(z$width),
                  width_mcse=sd(z$width)/sqrt(d$M),bias=mean(a[,1]-d$truth),
                  rmse=sqrt(mean((a[,1]-d$truth)^2)),
                  paired_minus_exact=mean(raw$covered-coverage),
                  gap_mcse=sd(raw$covered-coverage)/sqrt(d$M),
                  mean_abs_approximation=mean(abs(diff)))
print(tab)
save_tab(tab,"posterior_summary")
