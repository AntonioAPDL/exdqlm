# Record function formals once from the original package in a separate process.
args <- commandArgs(TRUE)
ns <- asNamespace("exdqlm")
snapshot <- function() {
  keys <- sort(getNamespaceExports(ns))
  v <- lapply(keys,function(k) {
    obj <- get(k,envir=ns)
    if(is.function(obj)) as.list(formals(obj)) else list()
  })
  names(v) <- keys
  v
}
if(args[1]=="record") {
  saveRDS(snapshot(),args[2])
} else {
  was <- readRDS(args[2]); now <- snapshot()
  a <- do.call(rbind,lapply(names(was),function(nm) {
    f <- was[[nm]]; g <- now[[nm]]
    data.frame(name=nm,kept=nm%in%names(now),prefix=identical(f,g[seq_along(f)]),
      added=paste(setdiff(names(g),names(f)),collapse=","))
  }))
  write.csv(a,args[3],row.names=FALSE)
  print(a[!a$prefix | !a$kept | a$added!="",],row.names=FALSE)
  print(setdiff(names(now),names(was)))
  stopifnot(all(a$kept),all(a$prefix))
}
