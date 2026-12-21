source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

param_grid <- expand.grid(size = c(1, 3, 8, 15, 30), prob = c(0.15, 0.3, 0.5, 0.7, 0.9))
res <- eval_dpq_grid("qnbinomOCL", qnbinomOCL, stats::qnbinom, seq(0.02, 0.98, length.out = 50), param_grid, discrete = TRUE)
expect_true(res$ok, info = res$info)
