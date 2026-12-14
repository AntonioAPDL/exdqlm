test_that("issued actions pool responses and preserve lead labels", {
  z <- exal_path_quantiles(cbind(c(0,0,10,30),rep(3,4)),c(.75,.5),c(3,1))
  expect_equal(z$raw_q,c(10,3,0,3))
  expect_equal(z$spread,c(10,1e-8,10,1e-8))
  expect_error(exal_path_quantiles(matrix(1:4,2),.5,c(1,1)),"horizons")
  expect_error(exal_rolling(1:10,3,1:2,function(...) z[1:2,],.75),"order")
})

test_that("pooled forecasts keep actual leads, calendar masses and unseen fallback", {
  x <- expand.grid(origin=1:8,horizon=1:3,level=c(.25,.75))
  x <- transform(x,training_end=origin,target_time=origin+horizon,
    available_time=origin+horizon+1,y=origin+horizon,spread=1,
    raw_q=ifelse(level==.25,10,-10),regime=ifelse(origin<=4,"a","b"))
  a <- exal_calibrate(x,"global",as_of=12,lead_ends=c(1,3),regime_mass=2)
  expect_equal(length(a$count),4)
  f <- transform(x[x$origin==8,],origin=12,training_end=12,
                 target_time=12+horizon,available_time=13+horizon)
  check <- predict(a,f)$corrected
  for(i in seq_len(nrow(f))) {
    d <- subset(x,level==f$level[i] & (horizon==1)==(f$horizon[i]==1))
    v <- c(rep(d$y[d$regime=="b"],nrow(d)),rep(d$y,2))
    expect_equal(check[i],unname(quantile(v,f$level[i],type=1)))
  }
  b <- exal_calibrate(x,"global",as_of=12,lead_ends=c(1,3))
  expect_equal(predict(a,transform(f,regime="new")),predict(b,f))
  expect_error(predict(a,transform(f,horizon=4)),"outside")
  expect_error(exal_calibrate(x,"global",as_of=Inf),"cutoff")
  u <- exal_uncertainty(a,B=6,newdata=f,block_length=2,seed=73,monotone=TRUE)
  expect_true(all(u$draws[,1:3]<=u$draws[,4:6]))
  expect_equal(u$weights[,1],u$weights[,9])
  expect_equal(exal_score(a,f,16,TRUE)$corrected,predict(a,f,monotone=TRUE)$corrected)
  expect_equal(predict(readRDS(local({p<-tempfile();saveRDS(a,p);p})),f),predict(a,f))
})
