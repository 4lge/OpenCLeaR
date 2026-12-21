source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(mean = c(-10, -1, 0, 2.5, 20), sd = c(0.2, 0.5, 1, 2.5, 10))
res <- eval_rng_grid("rnormOCL", rnormOCL, stats::rnorm, param_grid, n = 4000L)
expect_true(res$ok, info = res$info)
