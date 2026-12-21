source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(prob = c(0.05, 0.15, 0.3, 0.5, 0.75, 0.95))
res <- eval_dpq_grid("pgeomOCL", pgeomOCL, stats::pgeom, 0:30, param_grid, tol = 1e-5)
expect_true(res$ok, info = res$info)
