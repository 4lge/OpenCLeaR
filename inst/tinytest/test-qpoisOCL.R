source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(lambda = c(0.2, 1.0, 4.0, 10.0, 25.0, 50.0))
res <- eval_dpq_grid("qpoisOCL", qpoisOCL, stats::qpois, seq(0.02, 0.98, length.out = 50), param_grid, discrete = TRUE)
expect_true(res$ok, info = res$info)
