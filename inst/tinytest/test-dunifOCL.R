source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- data.frame(min = c(-10, -2, 0, 1, 5, -50), max = c(-1, 2, 1, 10, 25, 50))
res <- eval_dpq_grid("dunifOCL", dunifOCL, stats::dunif, function(p) seq(p$min - 1, p$max + 1, length.out = 80), param_grid, tol = 1e-5)
expect_true(res$ok, info = res$info)
