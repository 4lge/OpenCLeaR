## ==============================================================================
## BEFORE ALL TESTS: initialized in advance
## ==============================================================================

library(OpenCLeaR)

if (!EnsureOpenclInitialized()) {
    tinytest::exit_file("OpenCL infrastructure not available on this host")
} else {
    if (identical(Sys.getenv("_R_CHECK_CRAN_INCOMING_"), "true")) {
       tinytest::exit_file("Skipping time-intensive C++ OpenCL tests during CRAN incoming checks.")
    }
    ActivateDevice(0)
}

inline::registerPlugin("inlineCxxPlugin", OpenCLeaR::inlineCxxPlugin())
inline::registerPlugin("inlineCxxPluginFloat", OpenCLeaR::inlineCxxPluginFloat())
inline::registerPlugin("inlineCxxPluginDouble", OpenCLeaR::inlineCxxPluginDouble())

## ==============================================================================
## AFTER ALL TESTS: Cleanup of the .cl_cache directory
## ==============================================================================

## We register a finalizer to the current environment.
## This is guaranteed to be executed as soon as tinytest leaves the test environment.
reg.finalizer(environment(), function(e) {

    ## Determine the path to the .cl_cache in the temporary check directory
    ## Since devtools::check() sets the working directory to the test directory:
    cache_dir <- "./.cl_cache"

    if (dir.exists(cache_dir)) {
        message("\n [OpenCLeaR Clean] Remove .cl_cache from test directory...")

        ## Deletes the folder recursively and force delete (force = TRUE)
        unlink(cache_dir, recursive = TRUE, force = TRUE)

        if (!dir.exists(cache_dir)) {
            message(" [OpenCLeaR Clean].cl_cache cleaned successfully.")
        } else {
            warning(" [OpenCLeaR Clean].cl_cache could not be completely cleared.")
        }
    }
}, onexit = TRUE)

## ==============================================================================
## GRID TEST HELPERS (Parameter-Gitter ueber bereits kompilierte JIT-Funktionen)
## ==============================================================================

eval_dpq_grid <- function(name, ocl_fn, r_fn, eval_grid, param_grid,
                          tol = 1e-5, discrete = FALSE) {
  max_err <- 0
  worst_params <- NULL

  for (i in seq_len(nrow(param_grid))) {
    pars <- as.list(param_grid[i, , drop = FALSE])
    x_vec <- if (is.function(eval_grid)) eval_grid(pars) else eval_grid

    ref <- do.call(r_fn, c(list(x_vec), pars))
    got <- do.call(ocl_fn, c(list(x_vec), pars))

    valid <- is.finite(ref) | is.finite(got)
    if (any(valid)) {
      err <- max(abs(ref[valid] - got[valid]), na.rm = TRUE)
      if (is.finite(err) && err > max_err) {
        max_err <- err
        worst_params <- pars
      }
    }
  }

  p_str <- if (is.null(worst_params)) "" else paste(names(worst_params), unlist(worst_params), sep = "=", collapse = ", ")
  message(sprintf("📊 [Grid %2dx | %-12s] max diff: %.3e (worst: %s)",
                  nrow(param_grid), name, max_err, p_str))
  list(ok = if (discrete) (max_err == 0) else (max_err < tol),
       info = sprintf("%s diff %.3e at %s", name, max_err, p_str))
}

eval_rng_grid <- function(name, ocl_fn, r_fn, param_grid, n = 4000L, min_p = 1e-5) {
  min_pval <- 1.0
  worst_params <- NULL

  for (i in seq_len(nrow(param_grid))) {
    pars <- as.list(param_grid[i, , drop = FALSE])
    set.seed(1000 + i)
    ref_s <- do.call(r_fn, c(list(n), pars))
    got_s <- do.call(ocl_fn, c(list(n), pars))

    pval <- suppressWarnings(stats::ks.test(ref_s, got_s)$p.value)
    if (is.finite(pval) && pval < min_pval) {
      min_pval <- pval
      worst_params <- pars
    }
  }

  p_str <- if (is.null(worst_params)) "" else paste(names(worst_params), unlist(worst_params), sep = "=", collapse = ", ")
  message(sprintf("📊 [Grid %2dx | %-12s] min KS p-val: %.5f (worst: %s)",
                  nrow(param_grid), name, min_pval, p_str))
  list(ok = (min_pval > min_p),
       info = sprintf("%s KS p=%.5f at %s", name, min_pval, p_str))
}
