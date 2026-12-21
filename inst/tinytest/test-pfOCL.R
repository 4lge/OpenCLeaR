source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(df1 = c(1, 2, 5, 12, 30), df2 = c(2, 5, 10, 25, 60))
res <- eval_dpq_grid("pfOCL", pfOCL, stats::pf, seq(0.1, 10, length.out = 80), param_grid, tol = 1e-5)
expect_true(res$ok, info = res$info)
