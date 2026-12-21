source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(mean = c(-10, -1, 0, 2.5, 20), sd = c(0.2, 0.5, 1, 2.5, 10))
res <- eval_dpq_grid("qnormOCL", qnormOCL, stats::qnorm, seq(0.005, 0.995, length.out = 80), param_grid, tol = 1e-4)
expect_true(res$ok, info = res$info)
