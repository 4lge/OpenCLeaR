source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(lambda = c(0.2, 1.0, 4.0, 10.0, 25.0, 50.0))
res <- eval_dpq_grid("ppoisOCL", ppoisOCL, stats::ppois, function(p) 0:max(15L, as.integer(ceiling(p$lambda * 2.5))), param_grid, tol = 1e-5)
expect_true(res$ok, info = res$info)
