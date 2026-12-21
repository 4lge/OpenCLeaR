source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(min = c(-10, -2, 0, 1, 5, -50), max = c(-1, 2, 1, 10, 25, 50))
res <- eval_rng_grid("runifOCL", runifOCL, stats::runif, param_grid, n = 4000L)
expect_true(res$ok, info = res$info)
