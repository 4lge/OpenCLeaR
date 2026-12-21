source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(df = c(1, 2, 5, 10, 30, 100))
res <- eval_rng_grid("rtOCL", rtOCL, stats::rt, param_grid, n = 4000L)
expect_true(res$ok, info = res$info)
