source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(meanlog = c(-2, -0.5, 0, 1, 2.5), sdlog = c(0.2, 0.5, 1, 1.5, 2.5))
res <- eval_rng_grid("rlnormOCL", rlnormOCL, stats::rlnorm, param_grid, n = 4000L)
expect_true(res$ok, info = res$info)
