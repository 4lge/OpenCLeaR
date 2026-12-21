source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(rate = c(0.1, 0.5, 1.0, 2.5, 5.0, 15.0))
res <- eval_dpq_grid("dexpOCL", dexpOCL, stats::dexp, seq(0, 6, length.out = 80), param_grid, tol = 1e-5)
expect_true(res$ok, info = res$info)
