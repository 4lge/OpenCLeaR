source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

grid <- expand.grid(dim = c(2L, 3L, 5L), rho = c(0.0, 0.4, 0.8))
max_err_log <- 0
max_err_raw <- 0

for (i in seq_len(nrow(grid))) {
  d <- grid$dim[i]
  rho <- grid$rho[i]
  mu <- seq(-1.5, 2.5, length.out = d)
  scales <- seq(0.6, 1.8, length.out = d)
  Sigma <- (rho ^ abs(outer(seq_len(d), seq_len(d), "-"))) * outer(scales, scales)

  set.seed(200 + i)
  X <- matrix(rnorm(400L * d), nrow = 400L, ncol = d) %*% chol(Sigma) + rep(mu, each = 400L)

  err_log <- max(abs(mvtnorm::dmvnorm(X, mean = mu, sigma = Sigma, log = TRUE) -
                     dmvnormOCL(X, mean = mu, sigma = Sigma, log = TRUE)))
  err_raw <- max(abs(mvtnorm::dmvnorm(X, mean = mu, sigma = Sigma, log = FALSE) -
                     dmvnormOCL(X, mean = mu, sigma = Sigma, log = FALSE)))
  max_err_log <- max(max_err_log, err_log)
  max_err_raw <- max(max_err_raw, err_raw)
}

# Single vector input check
d_vec_r   <- mvtnorm::dmvnorm(c(0.5, -0.5, 1.0), mean = c(0, 0, 0), sigma = diag(3), log = TRUE)
d_vec_ocl <- dmvnormOCL(c(0.5, -0.5, 1.0), mean = c(0, 0, 0), sigma = diag(3), log = TRUE)

message(sprintf("📊 [Grid  9x | dmvnormOCL  ] max diff log: %.2e | raw: %.2e", max_err_log, max_err_raw))
expect_true(max_err_log < 1e-5)
expect_true(max_err_raw < 1e-5)
expect_true(abs(d_vec_r - d_vec_ocl) < 1e-5)

# Error handling
Sigma_bad <- matrix(c(1, 2, 2, 1), 2, 2)
expect_true(is.nan(dmvnormOCL(c(0, 0), mean = c(0, 0), sigma = Sigma_bad)))
expect_error(dmvnormOCL(c(0, 0, 0), mean = c(0, 0), sigma = diag(2)))
