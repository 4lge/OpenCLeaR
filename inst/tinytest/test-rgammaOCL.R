source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(shape = c(0.3, 0.8, 1.0, 2.5, 8.0), rate = c(0.2, 0.5, 1.0, 2.5, 6.0))
res <- eval_rng_grid("rgammaOCL", rgammaOCL, stats::rgamma, param_grid, n = 4000L)
expect_true(res$ok, info = res$info)
