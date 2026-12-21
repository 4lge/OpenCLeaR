source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(size = c(1L, 5L, 15L, 30L, 60L), prob = c(0.05, 0.25, 0.5, 0.75, 0.95))
res <- eval_rng_grid("rbinomOCL", rbinomOCL, stats::rbinom, param_grid, n = 4000L)
expect_true(res$ok, info = res$info)
