source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(meanlog = c(-2, -0.5, 0, 1, 2.5), sdlog = c(0.2, 0.5, 1, 1.5, 2.5))
res <- eval_dpq_grid("dlnormOCL", dlnormOCL, stats::dlnorm, seq(0.05, 15, length.out = 80), param_grid, tol = 1e-5)
expect_true(res$ok, info = res$info)
