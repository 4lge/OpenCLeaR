## Checked and tested in the following environments

* macOS (Intel with AMD Radeon/Intel UHD GPUs and Apple Silicon M-series),
  R 4.6.1, Apple OpenCL Framework (CL 1.2). Note: Intel CPUs on macOS >= 11
  are intentionally filtered out because Apple's OpenCL CPU runtime returns
  non-portable CVMS references instead of standalone binaries.
* Legacy OS X (Intel Core Duo and legacy Mac Radeon and Nvidia GPUs), 
  R 4.x.x MacPorts-based installation, Apple OpenCL Framework (CL 1.2).
* Linux installations on several hardware combinations, using Nvidia
  CUDA OpenCL, Intel oneAPI OpenCL (CPU and GPU), AMD ROCm OpenCL
  (note: recent APUs require Linux kernel >= 6.19 and
  `amdgpu.lockup_timeout=600000` to prevent driver lockups/timeouts; see
  `README.md` for details), and PoCL on various CPUs.
* Local Windows 11 with Nvidia CUDA and Intel oneAPI.
* Win-builder: No OpenCL runtime available; compilation succeeds because
  the Khronos OpenCL ICD Loader is built via CMake. Hardware-dependent
  tinytests, vignettes, and examples are gracefully skipped (see below).
* GitHub Actions CI across three platforms (`ubuntu-latest`, `macos-latest`,
  and `windows-latest`):
  - Linux (Ubuntu 24.04, Intel CPU with PoCL driver) and macOS (Apple Silicon
    M-series GPU via Apple OpenCL Framework): `R CMD check --as-cran`
    including examples, pre-built vignettes, and the `tinytest` suite.
  - Windows (`windows-latest`, headless runner without OpenCL ICD): clean
    CMake/Rcpp compilation via the bundled Khronos OpenCL ICD Loader;
    hardware-dependent tests are skipped.
* Fedora Linux 44 (Rawhide) containers with R-devel and GCC 16.2.1 (both
  standard LTO builds and AddressSanitizer/UBSAN instrumented builds with
  PoCL OpenCL runtime): `R CMD check --as-cran` with 0 ERRORs and 0 WARNINGs.
  Makefile targets for container build, update and R CMD checks are included.

## Known unsupported platforms

* Raspberry Pi OS with RustiCL: Compiles (after setting
  `RUSTICL_ENABLE=v3d`), loads, and detects the device, but kernel
  execution fails due to incomplete OpenCL support in the Mesa v3d driver.

## Test Environments & Platform-Specific Fixes

* **macOS Compatibility:** We explicitly implemented a hardware
  discovery filter for macOS on Intel hardware. Beside Apple
  deprecating the OpenCL CPU device for arm64 applications, its
  security implementation prevents Intel CPUs from passing our caching
  architecture in macOS >= 11. This is because Apple's OpenCL CPU runtime 
  returns non-portable CVMS references instead of standalone binaries, 
  rendering only the built-in iGPU safely accessible via the OpenCL framework 
  both on Apple Silicon and Intel Mac architectures.

* **Unified Floating-Point Abstraction:** The package has been
  thoroughly vetted using an abstract `real` mapping layer. This
  guarantees a flawless `R CMD check` execution cycle across both
  FP64-capable developer rigs (such as NVIDIA discrete cards) and
  FP32-only validation environments (integrated graphics
  architectures) without triggering compiler warnings or emulation
  latencies.

## R CMD check results

There were no ERRORs or WARNINGs.

There were some NOTEs, depending on the R version (R-oldrelease,
R-release, or R-devel):

* `Possibly misspelled words in DESCRIPTION`: False positives for
  technical terms such as `OpenCL`.
* `checking installed package size ... INFO`: The package includes
  compiled static/shared backend libraries, the standalone JIT compiler
  (`ocl_compiler`), pre-built HTML vignettes (including interactive 3D
  WebGL visualizations), and offline HTML reference documentation (`inst/doxygen`)
  for the bundled OpenCL C kernel library (`libkernel.cl`) as well as 
  the OpenCL-Wrapper Objects (`opencl.hpp`).
* `checking examples ... NOTE` (`oclFunction` > 5s): Initial invocation
  compiles and links the generated C++/Rcpp wrapper and OpenCL kernel
  on the fly; subsequent invocations reuse the cached binary.
* `checking pragmas in C/C++ headers`: Pragmas are inherited from
  upstream Khronos OpenCL/HPP headers to suppress cross-platform
  compiler diagnostics.
* `Found the following (possibly) invalid URLs`: The flagged URLs in
  `README.md` are valid and accessible in standard browsers; the NOTE
  is likely caused by bot/User-Agent restrictions on the target servers.

## Special Notes for the Reviewer

This package utilizes OpenCL via JIT compilation to run high-performance
algorithms on GPUs and CPUs, allowing seamless switching between locally
available OpenCL devices. This is achieved through a C++ framework that
abstracts low-level OpenCL C/C++ API calls into three core classes
(`Device`, `Memory`, and `Kernel`) alongside a convenient `oclFunction`
interface combining OpenCL kernels with Rcpp wrappers. The implementation
automatically adapts to the floating-point capabilities (`fp64`/`fp32`) of
the active OpenCL device via runtime compilation and C++ templating around
an abstract `real` type. The package also provides a library of OpenCL-C
kernel functions mimicking base R functions (e.g., `runif`, `dnorm`,
`qbinom`) and zero-allocation linear algebra solvers (`wls_gls_fit`,
`core_qr_ls_solve`), which are verified by the included `tinytest` suite
and documented in the bundled OpenCL C API reference (`open_cl_docs()` /
https://4lge.github.io/OpenCLeaR/).

To comply with CRAN policies for headless build servers, active hardware
tests are gracefully skipped during `R CMD check` when no physical GPU or
functional OpenCL ICD runtime is available, and all vignettes are shipped
as pre-rendered HTML documents via `R.rsp::asis`.

While CRAN's macOS check servers may provide an OpenCL-capable GPU,
running the full `tinytest` suite triggers numerous inline C++ and OpenCL
compilations requiring approximately 30 minutes, which would exceed
CRAN's check time limits. Therefore, the `tinytest` suite is skipped on
CRAN check servers by default (controlled via environment checks) and
intended to be run locally.

Please feel free to run the full test suite locally if OpenCL hardware
is available.

