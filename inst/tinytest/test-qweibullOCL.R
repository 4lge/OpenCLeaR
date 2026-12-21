source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(shape = c(0.4, 0.8, 1.5, 3.0, 6.0), scale = c(0.2, 0.8, 1.5, 3.0, 8.0))
res <- eval_dpq_grid("qweibullOCL", qweibullOCL, stats::qweibull, seq(0.01, 0.99, length.out = 80), param_grid, tol = 1e-5)
expect_true(res$ok, info = res$info)
