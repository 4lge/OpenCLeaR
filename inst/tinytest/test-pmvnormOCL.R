source("setup.R", local = TRUE)
if (!isTRUE(getOption("OpenCLeaR.initialized"))) exit_file("no OpenCL device available")

grid <- expand.grid(dim = c(2L, 3L, 5L), rho = c(0.0, 0.4, 0.8))
max_err <- 0

for (i in seq_len(nrow(grid))) {
  d <- grid$dim[i]
  rho <- grid$rho[i]
  mu <- seq(-0.5, 1.0, length.out = d)
  Sigma <- rho ^ abs(outer(seq_len(d), seq_len(d), "-"))
  lo <- mu - 1.2
  hi <- mu + 1.4
  if (d >= 3L) lo[1] <- -Inf

  p_r   <- as.numeric(mvtnorm::pmvnorm(lower = lo, upper = hi, mean = mu, sigma = Sigma))
  p_ocl <- as.numeric(pmvnormOCL(lower = lo, upper = hi, mean = mu, sigma = Sigma, n = 2e6L))
  max_err <- max(max_err, abs(p_r - p_ocl))
}

# Higher dimensional (dim = 8)
dim8 <- 8L
mu8 <- seq(-1, 1, length.out = dim8)
Sigma8 <- 0.5 ^ abs(outer(1:dim8, 1:dim8, "-"))
p_r_8   <- as.numeric(mvtnorm::pmvnorm(lower = rep(-1.5, dim8), upper = rep(1.5, dim8), mean = mu8, sigma = Sigma8))
p_ocl_8 <- as.numeric(pmvnormOCL(lower = rep(-1.5, dim8), upper = rep(1.5, dim8), mean = mu8, sigma = Sigma8, n = 3e6L))
max_err <- max(max_err, abs(p_r_8 - p_ocl_8))

message(sprintf("📊 [Grid 10x | pmvnormOCL  ] max diff (2D..8D): %.5f", max_err))
expect_true(max_err < 2e-3)

Sigma_bad <- matrix(c(1, 2, 2, 1), 2, 2)
expect_true(is.nan(as.numeric(pmvnormOCL(lower = c(-1, -1), upper = c(1, 1), mean = c(0, 0), sigma = Sigma_bad))))
