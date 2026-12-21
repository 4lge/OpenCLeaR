source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(shape = c(0.3, 0.8, 1.0, 2.5, 8.0), rate = c(0.2, 0.5, 1.0, 2.5, 6.0))
res <- eval_dpq_grid("qgammaOCL", qgammaOCL, stats::qgamma, seq(0.02, 0.98, length.out = 80), param_grid, tol = 1e-3)
expect_true(res$ok, info = res$info)
