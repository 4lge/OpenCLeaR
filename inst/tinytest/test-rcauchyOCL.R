source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(location = c(-10, -1, 0, 2.5, 15), scale = c(0.2, 0.5, 1, 2.5, 8))
res <- eval_rng_grid("rcauchyOCL", rcauchyOCL, stats::rcauchy, param_grid, n = 4000L)
expect_true(res$ok, info = res$info)
