source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(prob = c(0.05, 0.15, 0.3, 0.5, 0.75, 0.95))
res <- eval_dpq_grid("qgeomOCL", qgeomOCL, stats::qgeom, seq(0.02, 0.98, length.out = 50), param_grid, discrete = TRUE)
expect_true(res$ok, info = res$info)
