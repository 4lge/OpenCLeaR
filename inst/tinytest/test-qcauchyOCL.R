source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(location = c(-10, -1, 0, 2.5, 15), scale = c(0.2, 0.5, 1, 2.5, 8))
res <- eval_dpq_grid("qcauchyOCL", qcauchyOCL, stats::qcauchy, seq(0.01, 0.99, length.out = 80), param_grid, tol = 1e-4)
expect_true(res$ok, info = res$info)
