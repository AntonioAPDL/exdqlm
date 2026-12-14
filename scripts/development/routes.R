library(exdqlm)
set.seed(609)
options(exdqlm.max_iter=5,exdqlm.dynamic.ldvb.sigmagam=list(freeze_warmup_iters=0L,structured_grid_size=31L))
d <- expand.grid(transfer=c(FALSE,TRUE), explicit=c(FALSE,TRUE),
                 family=c("AL","fixed","free"),sigma=c("fixed","free"),
                 engine=c("LDVB","ISVB","cold","warm","slice","rw"), stringsAsFactors=FALSE)
d <- subset(d,!(explicit & engine %in% c("ISVB","rw")))
N=12
y=rnorm(N)
one <- function(transfer,explicit,family,sigma,engine) {
 a=list(y=y,p0=.4,model=polytrendMod(1,0,1),df=.95,dim.df=1,
    dqlm.ind=family=="AL",fix.gamma=family=="fixed",gam.init=if(family=="fixed") .2 else NA,
    fix.sigma=sigma=="fixed",sig.init=if(sigma=="fixed") 1.7 else NA,
    PriorSigma=list(a_sig=2.5,b_sig=1.5),verbose=FALSE)
 if(transfer)a=c(a,list(X=matrix(sin(seq_len(N))),lam=.6,tf.df=.95))
 if(explicit)a$scale_model=exal_scale(nodes=16)
 mc=!(engine %in% c("LDVB","ISVB"))
 if(mc){
   a$n.burn=3;a$n.mcmc=7;a$init.from.vb=engine=="warm"
   if(engine=="warm")a$vb_init_controls=list(method="ldvb",max_iter=5)
   if(engine %in% c("rw","slice"))a$mh.proposal=engine
 }else{
   a$n.samp=7
   if(engine=="ISVB")a$n.IS=128
 }
 fn=paste0("exdqlm",if(transfer)"Transfer",if(mc)"MCMC" else engine)
 f=do.call(fn,a)
 stopifnot(all(is.finite(f$samp.theta)),dim(f$samp.theta)[2]==N,dim(f$samp.theta)[3]==7,
           all(is.finite(f$samp.sigma)),all(f$samp.sigma>0))
 if(sigma=="fixed")stopifnot(all(f$samp.sigma==1.7))
 if(family=="fixed")stopifnot(all(f$samp.gamma==.2))
 if(family=="AL")stopifnot(all(f$samp.gamma==0))
 "pass"
}
d$result=NA_character_
for(i in seq_len(nrow(d))){
 d$result[i]=tryCatch(do.call(one,d[i,1:5]),error=function(e)conditionMessage(e))
 write.csv(d,"routes.csv",row.names=FALSE)
}
print(table(d$result));stopifnot(all(d$result=="pass"))
