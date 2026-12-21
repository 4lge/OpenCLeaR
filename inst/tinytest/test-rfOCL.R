source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(df1 = c(1, 2, 5, 12, 30), df2 = c(2, 5, 10, 25, 60))
res <- eval_rng_grid("rfOCL", rfOCL, stats::rf, param_grid, n = 4000L)
expect_true(res$ok, info = res$info)
