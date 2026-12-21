source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(rate = c(0.1, 0.5, 1.0, 2.5, 5.0, 15.0))
res <- eval_rng_grid("rexpOCL", rexpOCL, stats::rexp, param_grid, n = 4000L)
expect_true(res$ok, info = res$info)
