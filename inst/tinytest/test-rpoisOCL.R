source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(lambda = c(0.2, 1.0, 4.0, 10.0, 25.0, 50.0))
res <- eval_rng_grid("rpoisOCL", rpoisOCL, stats::rpois, param_grid, n = 4000L)
expect_true(res$ok, info = res$info)
