source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(location = c(-10, -1, 0, 2.5, 15), scale = c(0.2, 0.5, 1, 2.5, 8))
res <- eval_dpq_grid("pcauchyOCL", pcauchyOCL, stats::pcauchy, function(p) seq(p$location - 5*p$scale, p$location + 5*p$scale, length.out = 80), param_grid, tol = 1e-5)
expect_true(res$ok, info = res$info)
