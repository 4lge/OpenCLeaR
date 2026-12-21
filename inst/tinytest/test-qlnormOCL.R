source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(meanlog = c(-2, -0.5, 0, 1, 2.5), sdlog = c(0.2, 0.5, 1, 1.5, 2.5))
res <- eval_dpq_grid("qlnormOCL", qlnormOCL, stats::qlnorm, seq(0.01, 0.99, length.out = 80), param_grid, tol = 1e-4)
expect_true(res$ok, info = res$info)
