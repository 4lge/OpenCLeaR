source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

grid <- expand.grid(dim = c(2L, 3L, 5L), rho = c(0.0, 0.4, 0.8))
max_diff_mu  <- 0
max_diff_cov <- 0

for (i in seq_len(nrow(grid))) {
  d <- grid$dim[i]
  rho <- grid$rho[i]
  mu <- seq(-2, 4, length.out = d)
  scales <- seq(0.7, 1.5, length.out = d)
  Sigma <- (rho ^ abs(outer(seq_len(d), seq_len(d), "-"))) * outer(scales, scales)

  samples <- rmvnormOCL(150000L, mean = mu, sigma = Sigma)
  expect_equal(dim(samples), c(150000L, d))
  max_diff_mu  <- max(max_diff_mu,  max(abs(colMeans(samples) - mu)))
  max_diff_cov <- max(max_diff_cov, max(abs(cov(samples) - Sigma)))
}

message(sprintf("📊 [Grid  9x | rmvnormOCL  ] max diff mean: %.5f | cov: %.5f", max_diff_mu, max_diff_cov))
expect_true(max_diff_mu  < 0.015)
expect_true(max_diff_cov < 0.025)

Sigma_bad <- matrix(c(1, 2, 2, 1), 2, 2)
expect_true(all(is.nan(rmvnormOCL(10L, mean = c(0, 0), sigma = Sigma_bad))))
expect_error(rmvnormOCL(10L, mean = c(0, 0, 0), sigma = diag(2)))
