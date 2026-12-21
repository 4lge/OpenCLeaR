source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(df = c(1, 2, 5, 10, 30, 100))
res <- eval_dpq_grid("qtOCL", qtOCL, stats::qt, seq(0.02, 0.98, length.out = 80), param_grid, tol = 5e-3)
expect_true(res$ok, info = res$info)
