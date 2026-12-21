source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(df = c(1, 2, 5, 10, 25, 50))
res <- eval_dpq_grid("qchisqOCL", qchisqOCL, stats::qchisq, seq(0.02, 0.98, length.out = 80), param_grid, tol = 1e-3)
expect_true(res$ok, info = res$info)
