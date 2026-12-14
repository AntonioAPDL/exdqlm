# Rscript v11_desn.R /path/to/DESN /new/output [optional-issued-input.rds]
# The inputs are project-owned immutable snapshots. Do not source untrusted code.
args <- commandArgs(TRUE)
stopifnot(length(args) %in% 2:3)
src <- normalizePath(args[1],mustWork=TRUE)
dest <- args[2]
if (!dir.create(dest,recursive=TRUE)) stop("Choose a fresh output directory")
stopifnot(requireNamespace("digest",quietly=TRUE))
store_csv <- function(z,n) write.csv(z,file.path(dest,paste0(n,".csv")),row.names=FALSE)
file <- function(n) file.path(src,"pinned",paste0("joint_qdesn_",n))
read <- function(n) read.csv(file(paste0(n,".csv")),na.strings=c("","NA"))
manifest <- file.path(src,"provenance.csv")
stopifnot(digest::digest(file=manifest,algo="sha256")==
          "790258031d7ffe390a03473a7efd277e8985bceb8b1fabf3823b66701caedf3b")
prov <- read.csv(manifest)
pin <- file.path(src,"pinned",basename(prov$path))
stopifnot(!anyDuplicated(pin),all(file.exists(pin)))
blob <- function(p) {
  b <- readBin(p,"raw",file.info(p)$size)
  digest::digest(c(charToRaw(paste("blob",length(b))),as.raw(0),b),"sha1",serialize=FALSE)
}
prov$matches <- unname(vapply(pin,blob,""))==prov$git_blob
store_csv(prov,"source_check")
stopifnot(all(prov$matches))
sha <- function(n) digest::digest(file=file(paste0(n,".R")),algo="sha256")
reg <- read("functional_coverage_registry_v1")
pins <- read("mq1300_review_manifest_pins")
# Registry override from app_joint_review_registry at cbaef58.
normal <- which(reg$scenario_id=="normal_bridge")
stopifnot(length(normal)==1,reg$mq_status[normal]=="pending_final_packet")
reg$mq_source_head[normal] <- "52063e062f64a5fa80cacee29c46d23057fc3abf"
reg$mq_source_branch[normal] <- "work/joint-qdesn-normal-final-mcmc-score-v1-20261211"
reg$mq_runtime_locator[normal] <- "Article-Q-DESN---Version-2__wt__joint_normal_final_mcmc_score_v1_20261211"
reg$mq_runtime_relative[normal] <- "application/cache/joint_qdesn_normal_final_mcmc_score_v1_20261211"
reg$mq_status[normal] <- "normal_override"
ids <- c("independent_qdesn_rhs","joint_qdesn_rhs","independent_exqdesn_rhs","joint_exqdesn_rhs")
contracts <- lapply(grep("final_mcmc_score_v1.csv|operator_aligned_selection_v1_contract.csv",pin,value=TRUE),function(p){
  d <- read.csv(p)
  v <- setNames(d$value,d$name)
  heavy <- v[["scenario_id"]]=="persistent_heavy_tail"
  id_field <- if(heavy) "final_model_ids" else "model_ids"
  stopifnot(identical(strsplit(v[[id_field]],";",fixed=TRUE)[[1]],ids),
    v[["posterior_draws"]]=="126",v[["inner_paths_per_draw"]]=="16",
    v[["tail_rule"]]=="exponential_tail",v[[if(heavy)"final_report_uniform_count" else "report_uniform_count"]]=="32")
  if(!heavy) stopifnot(v[["forecast_operator"]]=="posterior_predictive_mixture",
    v[["required_predictive_mixture_sha256"]]==sha("recursive_predictive_mixture"),
    v[["required_dgp_oracle_sha256"]]==sha("recursive_dgp_oracle"),
    v[["required_score_helper_sha256"]]==sha("recursive_predictive_mixture_protected_v1"))
  data.frame(scenario_id=v[["scenario_id"]],design=unname(v["required_final_design_sha256"]),
    fixture=unname(v["required_fixture_sha256"]),spec=unname(v["required_selected_spec_sha256"]),
    rhs_tau0=unname(v["rhs_tau0"]),selection_reopened=unname(v["selection_reopened"]),
    modules_checked=!heavy,independent_seed=v[["independent_product_posterior_seed"]])
})
reg <- merge(merge(reg,pins),do.call(rbind,contracts))
stopifnot(nrow(reg)==8L,!anyDuplicated(reg$scenario_id))
store_csv(reg,"registry")
tau <- c(.05,.1,.25,.5,.75,.9,.95)
w <- c(.025,.1,.2,.25,.2,.1,.025)
cc <- read("functional_coverage_v1")
cfg <- setNames(cc$value,cc$name)
stopifnot(cfg[["simultaneous_band_claim"]]=="false", cfg[["selection_or_promotion_use_forbidden"]]=="true",
  all(as.numeric(strsplit(cfg[["quantile_grid"]],";")[[1]])==tau),
  all(as.numeric(strsplit(cfg[["trapezoidal_weights"]],";")[[1]])==w))
z <- read("mq1300_mq_score_summary")
keys <- c("scenario_id","model_id","inference_method")
stopifnot(nrow(z)==64,!anyDuplicated(z[keys]),setequal(z$scenario_id,reg$scenario_id),
  setequal(z$model_id,ids),setequal(z$inference_method,c("vb","mcmc")),
  all(z$model_id==paste0(z$fit_structure,ifelse(z$likelihood_family=="AL","_","_ex"),"qdesn_rhs")),
  all(z$policy=="posterior_predictive_mixture"),all(z$draw_coupling==ifelse(
    z$fit_structure=="joint","native_joint_rows","frozen_product_posterior_per_tau")),
  all(table(z$scenario_id,z$model_id,z$inference_method)==1),
  all(z$canonical_contract_crossing_pairs==0),!any(z$raw_readout_forecast_crossings_available))
cvg <- read("mq1300_functional_coverage_summary")
stopifnot(nrow(cvg)==1296)
pooled <- do.call(rbind,lapply(split(cvg,interaction(cvg[c(keys,"scope")],drop=TRUE)),function(g){
  cells <- subset(g,level_type=="tau")
  cells <- cells[order(cells$tau),]
  stopifnot(nrow(g)==9L,all(cells$tau==tau),all(cells$n_time==if(g$scope[1]=="fit")1300 else 990),
            max(abs(cells$coverage_95+cells$lower_miss_rate+cells$upper_miss_rate-1))<1e-10)
  data.frame(g[1,c(keys,"scope")],equal=mean(cells$coverage_95),weighted=weighted.mean(cells$coverage_95,w),
    equal_diff=mean(cells$coverage_95)-g$coverage_95[g$level_type=="pooled_equal_tau"],
    weighted_diff=weighted.mean(cells$coverage_95,w)-g$coverage_95[g$level_type=="pooled_acrps_weighted"])
}))
store_csv(pooled,"recomputed_inclusion")
stopifnot(nrow(pooled)==144,max(abs(c(pooled$equal_diff,pooled$weighted_diff)))<1e-12)
d0 <- subset(z,inference_method=="mcmc",select=c(scenario_id,model_id,score_rank_rhat,
  quantile_functional_max_rhat,functional_review,scalar_mixing_hard_gate))
d0$score_over_1.01 <- d0$score_rank_rhat>1.01
d0$functional_over_1.01 <- d0$quantile_functional_max_rhat>1.01
store_csv(d0,"mixing_screen")
print(colSums(d0[7:8]))
print(aggregate(cbind(equal,weighted)~scope+inference_method,subset(pooled,model_id %in% ids),range))
z$canonical <- z$canonical_origin_marginal_dgp_integrated_acrps
z$draw_mean <- z$posterior_score_mean
g <- interaction(z$scenario_id,z$inference_method)
z$canonical_rank <- ave(z$canonical,g,FUN=rank)
z$draw_rank <- ave(z$draw_mean,g,FUN=rank)
store_csv(z[c(keys,"draw_coupling","canonical","draw_mean","canonical_rank","draw_rank",
   "fit_raw_crossing_pairs_mean","raw_readout_forecast_crossings_available")],"rankings")
a <- subset(z,fit_structure=="independent")
b <- subset(z,fit_structure=="joint")
d <- merge(a,b,by=c("scenario_id","likelihood_family","inference_method"),suffixes=c("_ind","_mq"))
pair <- data.frame(d[1:3],canonical=d$canonical_mq-d$canonical_ind,draw_mean=d$draw_mean_mq-d$draw_mean_ind,
  crossing=d$fit_raw_crossing_pairs_mean_mq-d$fit_raw_crossing_pairs_mean_ind)
stopifnot(nrow(pair)==32L)
store_csv(pair,"mq_minus_independent")
d2 <- merge(subset(z,likelihood_family=="AL"),subset(z,likelihood_family=="exAL"),
            by=c("scenario_id","fit_structure","inference_method"),suffixes=c("_al","_ex"))
stopifnot(nrow(d2)==32L)
store_csv(data.frame(d2[1:3],canonical=d2$canonical_ex-d2$canonical_al,
  draw_mean=d2$draw_mean_ex-d2$draw_mean_al,realized=d2$canonical_realized_acrps_ex-d2$canonical_realized_acrps_al),
  "exal_minus_al_article")
print(aggregate(pair[4:6]<0,list(engine=pair$inference_method),sum))
print(table(z$inference_method,z$canonical_rank==1 & z$draw_rank!=1))
# Only load the seven unmodified modules containing the tested functions.
'%||%' <- function(a,b) if(is.null(a)) b else a
for (n in c("latent_path_design","synthesize_quantiles","joint_qdesn_pure_recursive_campaign",
    "joint_qdesn_recursive_mean_design","joint_qdesn_recursive_predictive_mixture",
    "joint_qdesn_recursive_dgp_oracle","joint_qdesn_dgp_integrated_acrps")) {
  f <- file.path(src,"pinned",paste0(n,".R"))
  e <- parse(f)
  for(expr in e) {
    stopifnot(identical(expr[[1]],as.name("<-")),identical(expr[[3]][[1]],as.name("function")))
    eval(expr)
  }
}
# Compact two-layer fixture to check the actual December routines.
# Coefficients are deterministic simulated stand-ins, not posterior estimates.
set.seed(115023)
N <- 105L
H <- 5L
S <- 5L
R <- 4L
K <- length(tau)
origins <- seq(60L,100L,by=5L)
map <- data.frame(origin_index=rep(seq_along(origins),each=H),horizon=rep(1:H,length(origins)),
  full_time_index=rep(origins,each=H)+1:H)
y <- as.numeric(arima.sim(list(ar=.67),N))
sc <- data.frame(dynamics_class="regime_shift_location_scale",regime_start_fraction=.75,
                 simulated_length=N,period=12)
selected <- data.frame(response_lags=2L,input_scale=.52)
ix <- 3:N; tr <- 8:58
f <- list(y=y,scenario_id="v11_tiny")
rv <- list(D=2L,n=c(3L,2L),alpha=c(.5,.8),act_f="tanh",act_k="identity",
  Q_is_identity=list(FALSE),Q=list(matrix(c(.5,0,0,.2,.1,.4),2)),
  W=list(matrix(rnorm(9,sd=.1),3),matrix(rnorm(4,sd=.1),2)),
  Win=list(matrix(rnorm(24,sd=.4),3),matrix(rnorm(4,sd=.4),2)))
raw <- app_joint_pure_raw_matrix(ix,y,selected,sc)
sp <- app_qdesn_reservoir_scale_inputs(raw[tr,])$scale_params
X <- app_qdesn_reservoir_scale_inputs(raw,scale_params=sp)$X
roll <- app_qdesn_roll_article_reservoir(X,rv,list(win_scale_bias=.52,win_scale_global=.52))$X_all
center <- colMeans(roll[tr,]);scale0 <- apply(roll[tr,],2,sd)
Z <- sweep(sweep(roll,2,center),2,scale0,"/")
design <- list(scenario_id=f$scenario_id,feature_contract="pure_recursive_v1",design_class="reservoir",
    row_meta=data.frame(full_time_index=ix),forecast_map=map,y=y[ix],train_local=tr,tau=tau,
    Z=Z,state_center=center,state_scale=scale0,dgp_row=sc,response_lags=2L,
    reservoir=rv,scale_params=sp)
tf <- app_joint_qmix_teacher_forced_audit(design,f,selected,match(map$full_time_index,ix))
store_csv(tf,"teacher_forced")
stopifnot(tf$status=="pass")
U <- matrix(runif(S*R*nrow(map)),S*R)
report_u <- (1:32-.5)/32
# Independent scalar recursion, state reconstruction and inverse-grid implementation.
step <- function(st,xx) {
  st[[1]] <- .5*st[[1]]+.5*as.vector(tanh(rv$W[[1]]%*%st[[1]]+rv$Win[[1]]%*%(.52*c(1,xx))))
  st[[2]] <- .2*st[[2]]+.8*as.vector(tanh(rv$W[[2]]%*%st[[2]]+rv$Win[[2]]%*%rv$Q[[1]]%*%st[[1]]))
  st
}
features <- function(t,v1,v2) {
  a <- 2*pi*(t-1)/12
  xx <- c(v1,v2,2*(t-1)/(N-1)-1,sin(a),cos(a),as.numeric(t>78),max(0,t-78)/27)
  (xx-sp$center)/sp$scale
}
st <- list(numeric(3),numeric(2)); snapshots <- list()
for(t in ix) {
  st <- step(st,features(t,y[t-1],y[t-2]))
  if(t %in% origins) snapshots[[length(snapshots)+1]] <- st
}
inverse <- function(q,u) {
  x <- approx(tau,q,xout=u,rule=2)$y
  i <- u<.05; j <- u>.95
  x[i] <- q[1]+min(diff(q[1:2])/log(2),10*sd(y[ix[tr]]))*log(u[i]/.05)
  x[j] <- q[7]-min(diff(q[6:7])/log(2),10*sd(y[ix[tr]]))*log((1-u[j])/.05)
  x
}
rec <- function(beta,alpha) {
  A <- array(NA_real_,c(nrow(map),K,S*R))
  for(i in 1:nrow(map)) {
    o <- map$origin_index[i]
    if(map$horizon[i]==1) {
      states <- rep(list(snapshots[[o]]),S*R)
      l1 <- rep(y[origins[o]],S*R);l2 <- rep(y[origins[o]-1L],S*R)
    }
    for(j in 1:(S*R)) {
      draw <- ceiling(j/R)
      s <- states[[j]] <- step(states[[j]],features(map$full_time_index[i],l1[j],l2[j]))
      feature <- (c(s[[2]],rv$Q[[1]]%*%s[[1]])-center)/scale0
      q <- alpha[draw,]+drop(feature%*%matrix(beta[draw,],ncol=K))
      A[i,,j] <- isoreg(tau,q)$yf
      l2[j] <- l1[j]
      l1[j] <- inverse(A[i,,j],U[j,i])
    }
  }
  A
}
# Quantiles of the predictive mixture vs the mean of its constituent quantiles.
mixture <- function(A) t(vapply(seq_len(dim(A)[1]),function(i) {
  q <- A[i,,,drop=FALSE]
  if(max(abs(sweep(q,2,q[1,,1])))<=1e-12) return(q[1,,1])
  v <- vapply(seq_len(dim(q)[3]),function(j) inverse(q[1,,j],report_u),numeric(32))
  as.numeric(quantile(v,tau,type=8))
},numeric(K)))
# Bounded endpoint checks, including a crossing and a plateau.
qtest <- c(-50,-1,0,.6,.4,1,60)
qclean <- isoreg(tau,qtest)$yf
ut <- c(.005,.05,.25,.48,.91,.999)
vt <- app_joint_qmix_inverse_rows(matrix(qtest,length(ut),K,byrow=TRUE),tau,ut,"exponential_tail",sd(y[ix[tr]]))
stopifnot(max(abs(vt-inverse(qclean,ut)))<1e-10)
# Independent Gaussian bank. Each column is a conditional forecast target.
g <- map$horizon; actual <- y[map$full_time_index]
mu <- .67^g*y[origins[map$origin_index]]
sy <- sqrt((1-.67^(2*g))/(1-.67^2))
bank <- sapply(seq_along(g),function(i) sort(rnorm(500,mu[i],sy[i])))
oracle <- list(sorted_response=bank,prefix_response=apply(bank,2,cumsum),observed_y=actual)
# Article output adapter for exdqlm's released-record API.
issued <- function(canonical,meta,model,observed,training_end,series_id,lag=0L) {
  stopifnot(is.matrix(canonical),is.data.frame(meta),nrow(meta)>0,
    length(model)==1L,nzchar(model),length(series_id)==1L,nzchar(series_id),
    !anyNA(c(model,series_id)),is.numeric(observed),all(is.finite(observed)),
    length(training_end) %in% c(1L,nrow(meta)),all(is.finite(training_end)),
    length(lag)==1L,is.finite(lag),lag==floor(lag))
  stopifnot(identical(dim(canonical),c(nrow(meta),length(tau))),
    !anyDuplicated(meta[c("origin_index","horizon")]),length(observed)==nrow(meta),
    all(is.finite(canonical)),all(apply(canonical,1,diff)>=-1e-12))
  t <- meta$full_time_index
  h <- meta$horizon
  stopifnot(length(t)==nrow(meta),all(is.finite(t)),all(is.finite(h)),
    all(training_end<=t-h),all(h>0),all(h==floor(h)),lag>=0,
    !anyDuplicated(data.frame(origin=t-h,horizon=h)),
    all(vapply(split(t-h,meta$origin_index),function(z) length(unique(z))==1L,logical(1))))
  data.frame(series=series_id,method_id=model,origin=t-h,horizon=h,target_time=t,
     training_end=training_end,available_time=t+lag,level=rep(tau,each=nrow(meta)),
     raw_q=as.vector(canonical),spread=pmax(1e-8,canonical[,5]-canonical[,3]),y=observed)
}
if(length(args)==3L) {
  bundle <- readRDS(args[3])
  stopifnot(is.list(bundle),identical(as.numeric(bundle$tau),tau))
  bundle$tau <- NULL
  store_csv(do.call(issued,bundle),"external_issued")
}
library(exdqlm)
metrics <- list()
base_alpha <- matrix(rep(qnorm(tau),each=S),S)+matrix(rnorm(S*K,sd=.21),S)
base_beta <- matrix(rnorm(S*K*4,sd=.085),S)
for(model in c("joint","independent")) {
  alpha <- base_alpha
  beta <- base_beta
  if(model=="independent") for(k in 1:K) {
    v <- sample.int(S)
    cols <- (k-1)*4+1:4
    beta[,cols] <- beta[v,cols];alpha[,k] <- alpha[v,k]
  }
  run <- function(fix) app_joint_qmix_particle_forecast(design,fix,selected,beta,alpha,U,R,
            tail_rule="exponential_tail",report_uniforms=report_u)
  a <- run(f)
  future <- f;future$y[61:N] <- rev(future$y[61:N])
  u <- run(future)
  prefix <- max(abs(u$canonical_q[1:H,]-a$canonical_q[1:H,]))
  A <- rec(beta,alpha)
  ca <- mixture(A)
  by_draw <- simplify2array(lapply(1:S,function(s) mixture(A[,,(s-1)*R+1:R,drop=FALSE])))
  sc0 <- app_joint_recursive_oracle_point_score(oracle,a$canonical_q,tau,w)
  losses <- sapply(1:K,function(k) {
    error <- sweep(bank,2,ca[,k])
    mean(error*(tau[k]-(error<0)))
  })
  score_diff <- abs(2*sum(w*losses)-sc0$origin_marginal_dgp_integrated_acrps)
  series <- issued(a$canonical_q,map,model,actual,60,f$scenario_id)
  fit <- exal_calibrate(subset(series,origin<85),"standardized",as_of=85,lead_ends=c(1,5))
  test <- subset(series,origin>=85)
  out <- exal_score(fit,test,N,TRUE)
  rho <- (series$y-series$raw_q)*(series$level-(series$y<series$raw_q))
  stopifnot(abs(2*sum(w*colMeans(matrix(rho,ncol=K)))-sc0$realized_acrps)<1e-10,
            nrow(out)==4L*H*K,all(out$origin>=fit$as_of),all(fit$records$available_time<=fit$as_of))
  store_csv(out,paste0("issued_",model))
  metrics[[model]] <- data.frame(model,prefix,canonical=max(abs(ca-a$canonical_q)),
    by_draw=max(abs(by_draw-a$posterior_q)),score_diff,
    mean_grid_disagreement=max(abs(ca-a$mean_conditional_q)),rows=nrow(out))
}
report <- do.call(rbind,metrics)
store_csv(report,"forecast_parity")
print(report)
stopifnot(max(report[2:5])<1e-10,all(report$mean_grid_disagreement>1e-3))
