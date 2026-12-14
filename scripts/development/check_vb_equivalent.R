# Independent R006 covariance and static regression, not maintainer v2.
library(exdqlm)
set.seed(6103)
x=seq(-1,1,length.out=14)
X=cbind(1,x)
y=x+rnorm(14)
M=as.exdqlm(list(m0=c(0,0),C0=matrix(c(2,1,1,1),2),
  FF=matrix(c(1,.2),2),GG=diag(2)))
options(exdqlm.max_iter=4)
R=6500
res=list()
for(method in c("reduced LDVB","reduced ISVB","Laplace")){
 a=list(y=y,p0=.35,model=M,df=1,dim.df=2,n.samp=R,verbose=FALSE,dqlm.ind=method!="Laplace")
 if(method=="Laplace")a$vb_control=list(sigmagam=list(factorization="laplace_delta",freeze_warmup_iters=0L))
 f=do.call(if(method=="reduced ISVB")exdqlmISVB else exdqlmLDVB,a)
 if(method=="Laplace"){
  b=unname(get_gamma_bounds(.35))
  V=f$gammasig.out$Hess.LD
  D=cbind(qlogis((f$samp.gamma-b[1])/diff(b)),log(f$samp.sigma))
 } else {
  V=f$theta.out$sC[,,1]
  D=t(f$samp.theta[,1,])
 }
 F=c(1,-1)
 est=cov(D)
 bad=tcrossprod(chol(V))
 se=sqrt((V^2+outer(diag(V),diag(V)))/(R-1))
 res[[method]]=data.frame(method,z=max(abs(est-V)/se),old_z=max(abs(bad-V)/se),
    ratio=drop(crossprod(F,est%*%F)/crossprod(F,V%*%F)))
}
r=do.call(rbind,res);print(r);write.csv(r,"covariance.csv",row.names=FALSE)
stopifnot(max(r$z)<5,all(abs(r$ratio-1)<.1))
cases=expand.grid(link=c("constant","log","affine","known"),engine=c("vb","warm","cold"),
  shape=c("free","fixed","AL"),scale=c("fixed","free"),stringsAsFactors=FALSE)
run=function(link,engine,shape,scale){
 sm=switch(link,constant=exal_scale(nodes=16),log=exal_scale("log",Z=matrix(x),nodes=16),
  affine=exal_scale("affine",Z=matrix(x),bounds=c(-.6,.6),support=c(-1,1),nodes=16),
  known=exal_scale("known",offset=1+.3*x,nodes=16))
 a=list(y=y,X=X,p0=.35,scale_model=sm,al.ind=shape=="AL",verbose=FALSE)
 if(scale=="fixed")a$fixed_sigma=.7
 if(shape=="fixed")a$fixed_gamma=.1
 if(engine=="vb")f=do.call(exalStaticLDVB,c(a,list(max_iter=6,n.samp=7))) else
   f=do.call(exalStaticMCMC,c(a,list(n.burn=3,n.mcmc=7,init.from.vb=engine=="warm",
     vb_init_controls=if(engine=="warm")list(max_iter=6))))
 stopifnot(all(is.finite(f$samp.beta)),all(is.finite(f$samp.sigma)),all(f$samp.sigma>0))
 if(scale=="fixed")stopifnot(all(f$samp.sigma==.7))
 if(shape=="fixed")stopifnot(all(f$samp.gamma==.1))
 if(shape=="AL")stopifnot(all(f$samp.gamma==0))
 "pass"
}
cases$result=NA_character_
for(i in 1:nrow(cases))cases$result[i]=tryCatch(do.call(run,cases[i,1:4]),error=function(e)conditionMessage(e))
write.csv(cases,"static.csv",row.names=FALSE);print(table(cases$result));stopifnot(all(cases$result=="pass"))
