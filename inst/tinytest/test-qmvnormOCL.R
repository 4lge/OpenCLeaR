source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

grid <- expand.grid(
  tail = c("lower.tail", "upper.tail", "both.tails"),
  rho  = c(0.0, 0.4, 0.75),
  stringsAsFactors = FALSE
)
mu3 <- c(1, 2, 3)
max_err <- 0

for (i in seq_len(nrow(grid))) {
  t_mode <- grid$tail[i]
  rho <- grid$rho[i]
  Sigma <- rho ^ abs(outer(1:3, 1:3, "-"))
  prob <- if (t_mode == "both.tails") 0.90 else 0.85

  q_r   <- mvtnorm::qmvnorm(prob, tail = t_mode, mean = mu3, sigma = Sigma)$quantile
  q_ocl <- as.numeric(qmvnormOCL(prob, tail = t_mode, mean = mu3, sigma = Sigma, n = 2e6L))
  max_err <- max(max_err, abs(q_r - q_ocl))
}

message(sprintf("📊 [Grid  9x | qmvnormOCL  ] max diff: %.5f", max_err))
expect_true(max_err < 0.015)

# Boundary values p = 0 and p = 1
Sigma3 <- 0.5 ^ abs(outer(1:3, 1:3, "-"))
expect_equal(as.numeric(qmvnormOCL(0, tail = "both.tails", mean = mu3, sigma = Sigma3)), 0)
expect_equal(as.numeric(qmvnormOCL(0, tail = "lower.tail", mean = mu3, sigma = Sigma3)), -Inf)
expect_equal(as.numeric(qmvnormOCL(1, tail = "lower.tail", mean = mu3, sigma = Sigma3)), Inf)

Sigma_bad <- matrix(c(1, 2, 2, 1), 2, 2)
expect_true(is.nan(as.numeric(qmvnormOCL(0.95, mean = c(0, 0), sigma = Sigma_bad))))
