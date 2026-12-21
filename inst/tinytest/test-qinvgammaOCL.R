source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

r_dinvgamma <- function(x, shape, rate) exp(shape*log(rate) - lgamma(shape) - (shape+1)*log(x) - (rate/x))
r_pinvgamma <- function(q, shape, rate) 1.0 - stats::pgamma(1.0 / q, shape = shape, rate = rate)
r_qinvgamma <- function(p, shape, rate) 1.0 / stats::qgamma(1.0 - p, shape = shape, rate = rate)
r_rinvgamma <- function(n, shape, rate) 1.0 / stats::rgamma(n, shape = shape, rate = rate)

param_grid <- expand.grid(shape = c(0.5, 1.2, 2.5, 5.0, 10.0), rate = c(0.2, 0.8, 2.0, 5.0, 10.0))
res <- eval_dpq_grid("qinvgammaOCL", qinvgammaOCL, r_qinvgamma, seq(0.02, 0.98, length.out = 80), param_grid, tol = 1e-3)
expect_true(res$ok, info = res$info)
