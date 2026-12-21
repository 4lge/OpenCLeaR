source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(shape1 = c(0.4, 0.8, 1.0, 2.5, 6.0), shape2 = c(0.4, 0.8, 1.0, 2.5, 6.0))
res <- eval_dpq_grid("dbetaOCL", dbetaOCL, stats::dbeta, seq(0.02, 0.98, length.out = 80), param_grid, tol = 1e-5)
expect_true(res$ok, info = res$info)
