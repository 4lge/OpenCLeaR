## ----setup, include=FALSE-----------------------------------------------------
knitr::opts_chunk$set(echo = TRUE, warning = FALSE, message = FALSE)
library(OpenCLeaR)


## ----execute_idw--------------------------------------------------------------
ActivateDevice(0)

idw_baseline_gpu <- (function() {
  .idw_ptr <- NULL
  function(x0, y0, x, y, z, p = 2.0, ...) {
    if (is.null(.idw_ptr)) {
      .idw_ptr <<- OpenCLeaR::oclFunction(
        signature = methods::signature(
          r_x0 = "numeric", r_y0 = "numeric",
          r_x = "numeric", r_y = "numeric", r_z = "numeric",
          p = "numeric"
        ),
        kernel_file = "idw_kernel.cl",
        interface_file = "idw_rcpp.cpp",
        ...
      )
    }
    .idw_ptr(x0, y0, x, y, z, p)
  }
})()

set.seed(777)
grid_n <- 200L
n_obs <- 500L
obs_x <- runif(n_obs, 0, 1000)
obs_y <- runif(n_obs, 0, 1000)
obs_z <- sin(obs_x / 200) * cos(obs_y / 200)

ax <- seq(0, 1000, length.out = grid_n)
targets <- expand.grid(x0 = ax, y0 = ax)

# Warm-up compilation pass
invisible(idw_baseline_gpu(targets$x0[1:10], targets$y0[1:10], obs_x, obs_y, obs_z, p = 2.0))

# Timed full-grid GPU evaluation (40,000 targets x 500 stations = 20,000,000 pairs)
t_gpu <- system.time({
  z_gpu <- idw_baseline_gpu(targets$x0, targets$y0, obs_x, obs_y, obs_z, p = 2.0)
})[["elapsed"]]
cat(sprintf("OpenCLeaR IDW elapsed time: %.4f s\n", t_gpu))


## ----benchmark_idw------------------------------------------------------------
t_r <- system.time({
  dx <- outer(targets$x0, obs_x, "-")
  dy <- outer(targets$y0, obs_y, "-")
  w <- 1.0 / (dx^2 + dy^2)
  w[is.infinite(w)] <- 1e16
  z_r <- as.vector((w %*% obs_z) / rowSums(w))
})[["elapsed"]]

cat(sprintf("Base R vectorized time: %.4f s | Speedup: %.2fx | Max abs diff: %.2e\n",
            t_r, t_r / t_gpu, max(abs(z_gpu - z_r))))

CleanCLCache()

