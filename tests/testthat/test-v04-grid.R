test_that("large Legendre grids retain symmetry, mass and polynomial exactness", {
  for(n in c(128,129,768)) {
    g <- .scale_grid(n,-2,3)
    expect_equal(nrow(g),n)
    expect_true(all(g[,2]>0) && all(diff(g[,1])<0))
    expect_lt(max(abs(g[,1]+rev(g[,1])-1)),1e-13)
    z <- (g[,1]-.5)/2.5
    for(k in c(0,2,50,2*n-2))
      expect_lt(abs(sum(g[,2]*z^k)-5/(k+1)),5e-13)
  }
})
