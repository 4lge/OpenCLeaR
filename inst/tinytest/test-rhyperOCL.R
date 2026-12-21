source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(m = c(5L, 10L, 20L, 15L, 30L, 12L), n = c(5L, 7L, 10L, 25L, 15L, 12L), k = c(4L, 8L, 12L, 10L, 20L, 24L))
res <- eval_rng_grid("rhyperOCL", rhyperOCL, stats::rhyper, param_grid, n = 4000L)
expect_true(res$ok, info = res$info)
