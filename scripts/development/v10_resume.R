# Rscript scripts/development/v10_resume.R OUTPUT
# Unix only. The dedicated Rscript child sends SIGINT solely to itself
# on entering the fourth weighted refit. The parent uses an untraced
# namespace to resume from disk and compare against complete runs.
library(exdqlm)
stopifnot(.Platform$OS.type=="unix")
args <- commandArgs(TRUE)
dest <- normalizePath(args[1],mustWork=TRUE)
options(exdqlm.scale_backend="cpp")
B <- 19L
if (length(args)==2) {
  tmp <- args[2]
  f <- readRDS(file.path(tmp,"base.rds"))
  set.seed(71103)
  before <- .Random.seed
  count <- 0L
  trace(".scale_refit",where=asNamespace("exdqlm"),print=FALSE,tracer=quote({
    count <<- count+1L
    if (count==4L) {
      cat("Child",Sys.getpid(),"interrupting itself inside refit 4\n")
      tools::pskill(Sys.getpid(),tools::SIGINT)
      Sys.sleep(.1)
    }
  }))
  stopped <- tryCatch({
    exal_uncertainty(f,B=B,seed=48150L,checkpoint=file.path(tmp,"saved"))
    FALSE
  },interrupt=function(cnd) TRUE)
  restored <- identical(before,.Random.seed)
  stopifnot(isTRUE(stopped),count==4L,restored)
  saveRDS(list(pid=Sys.getpid(),restored=restored,count=count,
         interrupted=stopped,library=find.package("exdqlm")),file.path(tmp,"child.rds"))
  quit("no",status=0)
}
check <- function() {
  tmp <- tempfile("disposable-v10-")
  dir.create(tmp)
  on.exit(unlink(tmp,recursive=TRUE))
  set.seed(71100)
  x <- seq(-1,1,length.out=16)
  y <- .3+.8*x+exp(.25*x)*rnorm(length(x))
  a <- exalStaticMCMC(y,cbind(1,x),.3,scale_model=exal_scale("log",Z=cbind(x)),
     fixed_gamma=.2,fixed_sigma=.35,n.burn=6,n.mcmc=11,verbose=FALSE)
  f <- exal_calibrate(a,"standardized")
  saveRDS(f,file.path(tmp,"base.rds"))
  file <- normalizePath(sub("^--file=","",grep("^--file=",commandArgs(),value=TRUE)[1]))
  rc <- system2(file.path(R.home("bin"),"Rscript"),shQuote(c(file,dest,tmp)),
           stdout=file.path(dest,"resume.child.log"),stderr=file.path(dest,"resume.child.log"))
  stopifnot(rc==0)
  child <- readRDS(file.path(tmp,"child.rds"))
  stopifnot(child$pid!=Sys.getpid(),child$interrupted,child$restored,
            identical(find.package("exdqlm"),child$library))
  path <- file.path(tmp,"saved")
  files <- list.files(path,pattern="^rep-",full.names=TRUE)
  stopifnot(length(files)==3L,length(list.files(path))==4L)
  stamps <- file.info(files)$mtime
  checksums <- tools::md5sum(files)
  new <- readRDS(file.path(tmp,"base.rds"))
  launch <- function(n,dir=NULL,seed=48150L) {
    old <- .Random.seed
    ans <- exal_uncertainty(new,B=B,workers=n,seed=seed,checkpoint=dir)
    stopifnot(identical(.Random.seed,old),ans$successful==B)
    ans
  }
  serial <- launch(1L)
  parallel <- launch(2L)
  resumed <- launch(2L,path)
  cached <- launch(1L,path)
  wrong <- tryCatch(launch(1L,path,48151L),error=conditionMessage)
  stopifnot(identical(serial,parallel),identical(serial,resumed),identical(serial,cached),
    identical(stamps,file.info(files)$mtime),identical(checksums,tools::md5sum(files)),
    length(list.files(path,pattern="^rep-"))==B,grepl("inputs differ",wrong))
  # Seeded calls restore absence of the RNG state as well as its value.
  old <- .Random.seed
  rm(".Random.seed",envir=.GlobalEnv)
  unseeded_parent <- exal_uncertainty(new,B=B,workers=1L,seed=48150L)
  stopifnot(!exists(".Random.seed",envir=.GlobalEnv,inherits=FALSE),
            identical(unseeded_parent,serial))
  assign(".Random.seed",old,envir=.GlobalEnv)
  m <- data.frame(case=c("serial","two_workers","two_workers_resume","serial_cache","no_prior_seed"),
   success=B,identical_to_serial=TRUE,rng_restored=TRUE,retained_from_interruption=c(0,0,3,3,0))
  write.csv(m,file.path(dest,"resume.csv"),row.names=FALSE)
  print(m)
  cat("Interrupted after 3 complete records. Original checkpoint times and hashes retained.\n")
  cat("Child RNG restored. Changed seed rejected.\n")
  cat("Package:",find.package("exdqlm"),"\n")
  cat("Shared object MD5:",unname(tools::md5sum(getLoadedDLLs()[["exdqlm"]][["path"]])),"\n")
  print(sessionInfo())
}
check()
