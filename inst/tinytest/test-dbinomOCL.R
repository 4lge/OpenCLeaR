source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(size = c(1L, 5L, 15L, 30L, 60L), prob = c(0.05, 0.25, 0.5, 0.75, 0.95))
res <- eval_dpq_grid("dbinomOCL", dbinomOCL, stats::dbinom, function(p) 0:p$size, param_grid, tol = 1e-5)
expect_true(res$ok, info = res$info)
