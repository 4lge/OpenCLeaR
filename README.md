
# 📦 OpenCLeaR: OpenCL Easy Access from R

[![Documentation](https://shields.io/badge/Documentation-pkgdown%20%2B%20Doxygen-blue)](https://4lge.github.io/OpenCLeaR/)

An **R package** designed to simplify writing high-performance
parallel algorithms in OpenCL directly from an active R interpreter
session. It orchestrates **CMake**, **Rcpp**, and a specialized fork
of **OpenCL-Wrapper** to deliver platform-independent Just-In-Time
(JIT) compilation and runtime execution grids.
    
OpenCLeaR removes the rigid barriers of traditional ahead-of-time
(AOT) package compilation. It allows developers to inject dynamic
mathematical functions, custom probability densities, or complex
neighborhood stencil masks straight into hardware-parallelized GPGPU
execution planes at runtime.

The underlying codebase is a fork of the **rcpp-cmake-template**
package outlined on Medium (see
`https://medium.com/@mail_17803/building-hardware-accelerated-r-packages-with-rcpp-and-cmake-a-practical-template-114d13b08a97`)
and hosted at GitHub
(`https://github.com/jmaerte/cmake-rcpp-template`).

------------------------------------------------------------------------

## ✨ Highlights

- ✅ **Dynamic JIT Compilation Pipeline:** Compile arbitrary OpenCL C
  kernel strings at runtime using an automated host-interface gateway
  powered by `oclFunction()`. This functionality is made accessible
  via the **inline** package using the provided plugin and provides
  simple Rcpp integration to access the OpenCL backend.
- ✅ **Platform-Independent Topologies:** Platform-independent
  configuration and linkage is achieved using **CMake**, this is
  inherited from **rcpp-cmake-template** package as upstream
  dependency. It is tested across Linux, macOS and Windows platforms
  and makes OpenCL platforms based on NVIDIA CUDA, AMD ROCm, Intel
  oneAPI (CPU & GPU), Apple OpenCL Framework (macOS Apple
  Silicon/Intel), and vendor agnostic Portable Computing Language
  (PoCL) useable.
- ✅ **C++ Abstraction of low level OpenCL work:** Easy access to
  lowlevel OpenCL interface is available via a C++ interface taken
  from (a fork of) \*\* ProjectPhysX/OpenCL-Wrapper\*\* featuring
  `Device`, `Memory` and `Kernel` classes, originating from
  `https://github.com/ProjectPhysX/OpenCL-Wrapper`
- ✅ **Built-in OpenCL C Library:** OpenCL kernels have optional
  access to a kernel library providing some alternatives to R/Rcpp
  functions. This currently covers a collection of
  `r|d|p|q<distribution>` functions like `rnorm`, `dnorm`, `pnorm`,
  `qmvnorm` and so on. Some linear algebra functions are also
  available currently enabling full Generalized Least Squares
  (`wls_gls_fit`) and Cholesky decomposition workflows. Via the
  `math_lib` argument, you can also extend and chain multiple helper
  libraries in order across packages and local files, e.g., `math_lib
  = c("libkernel.cl", "./mylib.cl", "otherpkg::extra.cl")`.
- ✅ **Persistent Binary Cache Management:** Utilizes scoped
  Immediately Invoked Function Expression (IIFE) closure patterns to
  cache compiled device binaries within the active R session,
  eliminating compilation overhead across iterative operations. OpenCL
  binaries are also cached in a subdirectory structure located at
  `.cl_cache` in the working directory.
- ✅**Modern C++20 Compliance:** Fully engineered for modern
  toolchains (GCC \>= 14, MSVC) guaranteeing clean, warning-free CRAN
  package checks. But it also detects and works on older setups like
  legacy OSX 10.11 to 10.13 using decade old NVidia hardware. \_\_\_

## 📁 Project Structure

``` text
OpenCLeaR
│   # Package metadata files; configure scripts manage environment setup
│
├── src
│   │   # *.cpp scripts defining the Rcpp host-device interface layer
│   │
│   └── backend
│       │   # A standalone, modular CMake abstraction project
│       │
│       ├── include
│       │   └── # Public abstract headers mapped cleanly to Rcpp signatures
│       │
│       ├── src
│       │   └── internal  # Private implementation headers managing core mechanics
│       │
│       └── lib
│           └── # Embedded Khronos OpenCL C++ binding headers
│   
├── R
│   └── # User-facing caller scripts and cached IIFE oclFunction wrappers
│
├── vignettes
│   └── # High-density profiling guides tracking MCMC and Geostatistical speedups
│
└── inst
    └── # Runtime compute templates exported directly to the client session
        ├── kernel     # Core OpenCL C template kernels (e.g., kriging, variography)
        └── interface  # Lightweight Rcpp execution body fragments
```

📝 **Note:** Public headers (`backend/include`) define C/C++
interfaces compatible with `Rcpp`; they should not include external
library headers as `Rcpp` does not link against them. Private headers
(`backend/src/internal`) manage actual implementation details,
allowing clean abstraction.

## ⚙️ Backend with CMake

The `src/backend` directory is a standalone **CMake** project. It
builds a static library (`libBACKEND.a` / `BACKEND.a`) that is
automatically linked into the R package shared object (`OpenCLeaR.so` / `.dll`).

- CMake handles all platform-dependent paths and setup.

## 📂 The `inst` Folder

The `inst/` directory contains runtime resources, `.cl` kernels at
`inst/kernel` and `.cpp` interfaces at `inst/interface`. During
installation, these files are installed at the `kernel` and
`interface` directory of the installed library and can be accessed in
R via:

``` r
system.file("kernel", package = "OpenCLeaR")
system.file("interface", package = "OpenCLeaR")
```

A simple example can be run from here:

``` r
source(paste(system.file("examples", package = "OpenCLeaR"),"idw.R",sep="/"))
```

## ⚙️ Package administration

Development task like NAMESPACE generation are automated via a Makefile:

``` bash
touch NAMESPACE.in
make NAMESPACE

make RdFiles

make src/RcppExports.cpp

   ...
```

Default workflow is:
``` bash
make dist-clean
make deploy
make check-cran
make docker-check-gcc16
make docker-check-asan
```

## 🖥️ Supported Hardware & Platform Notes

**OpenCLeaR** works across GPUs and CPUs on Linux, macOS, and Windows,
provided a functional OpenCL ICD runtime is installed.

### Tested Platforms & Runtimes

- **Linux:** Nvidia CUDA OpenCL, Intel oneAPI OpenCL (CPU & GPU), AMD
  ROCm OpenCL, and PoCL (CPU).
- **macOS / Legacy OS X:** Apple OpenCL Framework (CL 1.2) on Intel
  Macs (AMD Radeon / Intel UHD GPUs / Nvidia GPUs) and Apple Silicon
  M-series. 
  - *Note 1: Intel CPUs on macOS \>= 11 are intentionally
    filtered out because Apple's OpenCL CPU runtime returns non-portable
    CVMS references instead of standalone binaries.* 
  - *Note 2: When running on legacy systems with Nvidia hardware and OSX 
    \<=10.13 you need rather modern compilers setup via homebrew or 
    macports in /usr/local or /opt/local , try to get the latest possible 
    version there.*
- **Windows:** Nvidia CUDA OpenCL and Intel oneAPI OpenCL. *(If no
  OpenCL runtime is present at build time, compilation still succeeds
  via the bundled Khronos OpenCL ICD Loader).*

### Known Limitations

- **Raspberry Pi OS (Mesa RustiCL):** Compiles (with
  `RUSTICL_ENABLE=v3d`), loads, and detects the device, but kernel
  execution fails due to incomplete OpenCL support in the Mesa `v3d`
  driver.

### Yet to be tested Platforms

- **Nvidia TEGRA** TBD

------------------------------------------------------------------------

## 📦 Installation & System Prerequisites

Since **OpenCLeaR** compiles custom C++ extensions and links into
hardware-level OpenCL drivers on the fly, a few system-level
development tools and runtimes must be installed before installing the
R package.

### 1. System Prerequisites

Choose your operating system to set up the build chain and OpenCL runtime:

#### 🐧 Linux (Ubuntu / Debian / Mint)

Install the essential compiler tools, **CMake**, and standard OpenCL headers:

``` bash
sudo apt update
sudo apt install build-essential cmake opencl-headers
```

To enable hardware-level execution, fetch the production-ready compute
runtimes matching your silicon:

##### ▪ NVIDIA CUDA OpenCL (NVIDIA GPUs and TEGRA SOCs)

Do not install the stripped-down Ubuntu upstream drivers. Set up the
official NVIDIA network repository to get the full deployment kit
containing development headers and the runtime ICD:

``` bash
# 1. Install the repository architecture requirements
sudo apt install coreutils

# 2. Fetch the official NVIDIA pinfile and repository details (example for Ubuntu 24.04)
wget https://nvidia.com/compute/cuda/repos/ubuntu2404/x86_64/cuda-ubuntu2404.pin
sudo mv cuda-ubuntu2404.pin /etc/apt/preferences.d/cuda-repository-pin-600
sudo apt-key adv --fetch-keys https://nvidia.com/compute/cuda/repos/ubuntu2404/x86_64/3bf863cc.pub
sudo add-apt-repository "deb https://nvidia.com/compute/cuda/repos/ubuntu2404/x86_64/ /"

# 3. Update index and install the mandatory OpenCL runtime packages
sudo apt update
sudo apt install cuda-drivers-target-opencl opencl-icd-loaders
```

##### ▪ AMD ROCm OpenCL (Radeon GPUs, Ryzen APUs / Strix Halo)

To prevent driver signature and scheduling mismatches, use the
official AMD packages:

``` bash
# Detect Ubuntu codename (e.g., focal, jammy, noble)
UBUNTU_CODENAME=$(. /etc/os-release && echo "${VERSION_CODENAME}")

# Split repository host and paths to avoid URL formatting issues
ROCM_HOST="https://repo.radeon.com"
ROCM_KEY_PATH="/rocm/rocm.gpg.key"

# Ubuntu 20.04 (focal) was dropped in ROCm 6.0+, fall back to 5.7.
# Newer releases (jammy, noble, ...) can use "latest" (7.2.x) or a pinned version like "6.3".
if [ "${UBUNTU_CODENAME}" = "focal" ]; then
    ROCM_VER="5.7"
else
    ROCM_VER="latest"
fi

ROCM_REPO_PATH="/rocm/apt/${ROCM_VER}"

# 1. Download and register the AMD repository GPG signing key
sudo mkdir -p /etc/apt/keyrings
sudo rm -f /etc/apt/keyrings/rocm.gpg
wget -qO- "${ROCM_HOST}${ROCM_KEY_PATH}" | gpg --dearmor | sudo tee /etc/apt/keyrings/rocm.gpg > /dev/null
sudo chmod 644 /etc/apt/keyrings/rocm.gpg

# 2. Add the matching ROCm APT repository
echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/rocm.gpg] ${ROCM_HOST}${ROCM_REPO_PATH} ${UBUNTU_CODENAME} main" | sudo tee /etc/apt/sources.list.d/rocm.list

# 3. Prioritize AMD packages over native Ubuntu packages
printf "Package: *\nPin: release o=repo.radeon.com\nPin-Priority: 600\n" | sudo tee /etc/apt/preferences.d/rocm-pin

# 4. Update package index and install the OpenCL runtime
sudo apt update && sudo apt install -y rocm-opencl-runtime
```

##### ▪ Intel oneAPI (Core/Xeon CPUs & Arc/Iris Graphics)

To get the official Intel compute runtime libraries execute the following as root:

``` bash
# 1. Download the Intel package signing credentials
rm -f /usr/share/keyrings/intel-oneapi.gpg
apt update && apt install -y gnupg wget
wget -qO- https://apt.repos.intel.com/intel-gpg-keys/GPG-PUB-KEY-INTEL-SW-PRODUCTS.PUB | gpg --dearmor | tee /usr/share/keyrings/intel-oneapi.gpg > /dev/null
chmod 644 /usr/share/keyrings/intel-oneapi.gpg
# 2. Add the oneAPI repo:
curl -fsSL https://apt.repos.intel.com/intel-gpg-keys/GPG-PUB-KEY-INTEL-SW-PRODUCTS.PUB | sudo gpg --dearmor -o /usr/share/keyrings/intel-oneapi.gpg
echo "deb [signed-by=/usr/share/keyrings/intel-oneapi.gpg] https://apt.repos.intel.com/oneapi all main" | sudo tee /etc/apt/sources.list.d/intel-oneapi.list
# 3. Final install step
apt update && apt install -y intel-oneapi-toolkit
```
Note this downloads the complete toolkit, which needs roughly 9GB disk space. 

Alternatively you could search for installation instructions only targeting the OpenCL part. 

##### ▪ PoCL (Hardware-Independent CPU Fallback)

If you operate in pure headless sandbox virtualizations or
non-accelerated CI runners without access to physical silicon, run the
Portable Computing Language (PoCL) vendor package:

``` bash
sudo apt install pocl-opencl-icd
```

#### 🍏 macOS

You can set up the build chain either via **Homebrew** or **MacPorts**:

Ensure the Xcode command-line compiler tools are installed:

``` bash
xcode-select --install
```

##### Using Homebrew:

Install **CMake**: `bash    brew install cmake`

##### Using MacPorts:

Install **CMake**: `bash    sudo port install cmake`

*(Note: No separate OpenCL driver installation is required. macOS
automatically provides the system-wide Apple OpenCL Framework, though
Intel-based CPU execution is filtered out for stability on newer OS
versions)*.

#### 🪟 Windows

1.  Download and install **Rtools** matching your specific R version.
2.  Download and install **CMake** (ensure it is added to your system
    `PATH` during installation).
3.  Ensure an OpenCL ICD provider is active (e.g., via NVIDIA CUDA or
    Intel oneAPI). If no hardware driver is present at compile time,
    OpenCLeaR safely falls back to compiling via its bundled static
    Khronos ICD loader but it will fail to use OpenCL.

Note that you can efficiently use **Scoop** (`https://scoop.sh`), an
`apt` or `port` like installer, under Windows to complete this task
(maybe switch your R installation completely to scoop).

To set up the complete build chain via **Scoop**, open PowerShell and run:

``` powershell
# Install CMake
scoop install cmake

# Install Rtools (provided via the 'linwin' bucket)
scoop bucket add linwin
scoop install rtools
```

------------------------------------------------------------------------

### 2. Installing the R Package

Once your system tools (**CMake** and compiler) are verified, open
your R session and run the installation pipeline via the `remotes`
package:

``` r
# Install the remotes manager if not already installed
if (!requireNamespace("remotes", quietly = TRUE)) {
  install.packages("remotes")
}

# Install OpenCLeaR directly from GitHub
remotes::install_github("4lge/OpenCLeaR")
```

### 🔧 3. Linux / AMD ROCm Tuning (GPUs & APUs)

Note that for ROCm to be usable you need to have AMDs `rocm-llvm`
package installed because the OpenCL compiler included in package
OpenCLeaR (ocl_compiler{,.exe}) resorts to /opt/rocm/bin/clang for
kernel compilation.

When running long-running OpenCL kernels or large memory allocations
on AMD hardware under Linux (especially recent RDNA 3 / 3.5 APUs such
as Ryzen AI / Strix Point / Strix Halo using `amdgpu` and ROCm),
default driver watchdogs and memory caps may trigger GPU ring timeouts
or allocation errors. Consider applying the following system
adjustments:

1.  **Kernel & Firmware Version (RDNA 3.5 / Strix):** Use **Linux
    kernel \>= 6.19** together with up-to-date `linux-firmware`
    (`firmware-amd-graphics`) to avoid MES scheduler / firmware
    lockups under compute load. *(On older kernels 6.12–6.18, adding
    `amdgpu.cwsr_enable=0` to the kernel command line can serve as a
    workaround).*

2.  **Increase the GPU Watchdog Timeout:** Recent Linux kernels
    enforce a default `amdgpu` lockup timeout of only **2000 ms (2
    seconds)**. For compute-heavy kernels, increase this limit in
    `/etc/default/grub` (`GRUB_CMDLINE_LINUX_DEFAULT`) and run
    `update-grub` *(Value is in milliseconds; `600000` = 10
    minutes).*:

    ``` text
    amdgpu.lockup_timeout=600000
    ```

3.  **Unlock Full Unified Memory on APUs (Optional):** To allow OpenCL
    buffers to utilize more than the default shared system memory
    (GTT) limit on APUs configured with large physical RAM pools,
    append the TTM page constraints (calculated in 4 KB pages; e.g.,
    `25165824` for 96 GB systems) to your kernel boot parameters:

    ``` text
     ttm.pages_limit=25165824 ttm.page_pool_size=25165824 
    ```

    *(Note: Modern kernels use `ttm.*` instead of the deprecated `amdttm.*` or `amdgpu.gttsize` parameters).*

### 4. Portability Note: 64-Bit Integers (`long long`) & Private Memory on Apple Silicon (macOS Metal)

When writing OpenCL kernels intended to run seamlessly across
desktop/server GPUs (NVIDIA, AMD, Intel) and **Apple Silicon
(M1–M4)**, two hardware/compiler restrictions in Apple's
OpenCL-over-Metal backend (`cl2Metal`) can cause pipeline creation to
fail silently without a compiler syntax error:

1.  **Avoid `long long` (64-bit integer arithmetic) in device code:**
    Although OpenCL 1.2 specifies 64-bit integers, Apple's `cl2Metal`
    translator rejects several 64-bit integer operations (such as
    64-bit modulo `%`, division, or complex buffer offset indexing
    using `long long`) during pipeline compilation.
    - **Symptom:** `UNSUPPORTED (log once): createKernel:
      newComputePipelineState failed` followed by `OpenCL error: There
      is no OpenCL kernel with name "..."`.
    - **Fix:** Use `int` or `uint` for buffer offsets and loop indices (sufficient for up to $2^{32} - 1 \approx 4.29 \times 10^9$ elements).
2.  **Keep thread-private (`__private`) memory compact (`RNGkind =
    "Xorshift128"`):** Apple Silicon GPUs enforce a strict per-thread
    `__private` memory and register budget (roughly 4 KB including
    call stack). The default Mersenne Twister (`MT19937`) state alone
    occupies **2,500 bytes** (`uint mt[624]`) per thread,
    which—combined with local arrays—can exceed the pipeline budget in
    complex kernels.
    - **Fix:** Use `RNGkind = "Xorshift128"` in your `oclFunction()`
      call. Through OpenCLeaR's `INIT_RNG` / `RNG_ARGS` abstraction,
      all random number generators (`runif`, `rnorm`, `rgamma`,
      `rmvnorm`, etc.) automatically switch to a **16-byte
      Xorshift128** state without changing a single function call in
      your kernel code.

## 🧪 Example Use Case: Inverse Distance Weighting (IDW)

The core function of **OpenCLeaR** is `oclFunction()`. It automates
compiling an OpenCL C kernel alongside an Rcpp wrapper. It creates a
self-adapting, JIT-compiled function that manages hardware precision
shifts (FP32/FP64) internally and utilizes an optimized global RAM
cache.

### 1. The OpenCL Kernel (`inst/kernel/idw_kernel.cl`)

This kernel executes on the GPU. The architecture-dependent
placeholder `real` is dynamically defined as `float` or `double` at
runtime depending on your active hardware capabilities.

``` c
__kernel void idw_kernel(__global const real* x0, __global const real* y0, __global real* z0,
                         __global const real* x,  __global const real* y,  __global const real* z,
                         const int n0, const int n, const real p) {
    int i = get_global_id(0);
    if (i >= n0) return;

    real wsum = 0.0, num = 0.0;
    for (int j = 0; j < n; j++) {
        real d = sqrt((x0[i]-x[j])*(x0[i]-x[j]) + (y0[i]-y[j])*(y0[i]-y[j]));
        if (d < 1e-9) { z0[i] = z[j]; return; }
        real w = 1.0 / pow(d, p);
        wsum += w; 
        num += w * z[j];
    }
    z0[i] = num / wsum;
}
```

### 2. The Rcpp Interface (`inst/interface/idw_rcpp.cpp`)

This C++ snippet manages memory allocation on the OpenCL device. Data
is mapped efficiently using memory abstraction layers and handles data
exchange safely without DLL locks.

``` cpp
NumericVector x0(r_x0);
NumericVector y0(r_y0);
NumericVector x(r_x);
NumericVector y(r_y);
NumericVector z(r_z);

int n0 = x0.size();
int n = x.size();
NumericVector r_z0(n0);

// Allocate device memory utilizing the active device pointer
Memory<real> gpu_x0(*device, n0);
Memory<real> gpu_y0(*device, n0);
Memory<real> gpu_z0(*device, n0);
Memory<real> gpu_x(*device, n);
Memory<real> gpu_y(*device, n);
Memory<real> gpu_z(*device, n);

// Populate host memory structures
for(int i=0; i<n0; ++i) { gpu_x0[i] = x0[i]; gpu_y0[i] = y0[i]; }
for(int j=0; j<n; ++j)  { gpu_x[j] = x[j]; gpu_y[j] = y[j]; gpu_z[j] = z[j]; }

// Push buffers to the OpenCL device
gpu_x0.write_to_device(); gpu_y0.write_to_device();
gpu_x.write_to_device();  gpu_y.write_to_device(); gpu_z.write_to_device();

// Enqueue and execute the JIT-compiled kernel
Kernel k(*device, n0, "idw_kernel", gpu_x0, gpu_y0, gpu_z0,
         gpu_x, gpu_y, gpu_z, n0, n, as<real>(p));
k.run();

// Read result matrix back to host RAM
gpu_z0.read_from_device();
for(int i=0; i<n0; ++i) r_z0[i] = gpu_z0[i];

return r_z0;
```

### 3. Encapsulating the Persistent Functional Cache in R

In R, you stitch both files together using `oclFunction()`. The call
pattern utilizes an **Evaluate-in-Place** pipeline via a double
closure `()(...)`:

``` r
library(OpenCLeaR)

# 1. Activate your target OpenCL backend hardware (e.g., GPU)
ActivateDevice(0)

# 2. Construct the hardware-adaptive JIT wrapper function
idw_gpu <- oclFunction(
    signature = signature(r_x0="numeric", r_y0="numeric", r_x="numeric",
                          r_y="numeric", r_z="numeric", p="numeric"),
    kernel_file    = "idw_kernel.cl",
    interface_file = "idw_rcpp.cpp"
)

# 3. Execute the function. Sub-sequent hardware switches are handled automatically.
result <- idw_gpu(target_x, target_y, source_x, source_y, source_z, p = 2.0)
```

### 4. Encapsulate the function in a R wrapper ready to be used in your library

After development of your function you may use this cached IIFE
function (Immediately Invoked Function Expression):

``` r
if (getRversion() >= "2.15.1") {
    utils::globalVariables(".idw_ocl_internal")
}

##' Inverse Distance Weighting (IDW) parallelized via OpenCL
##'
##' @name idwOCL
##' @param x0    vector of target x-coordinates.
##' @param y0    vector of target y-coordinates.
##' @param x     vector of known source x-coordinates.
##' @param y     vector of known source y-coordinates.
##' @param z     vector of known source values.
##' @param p     power parameter (distance weight).
##' @param ...   arguments passed through to \code{\link{oclFunction}}
##' @return A numeric vector of interpolated values.
##' @export
idwOCL <- (function() {
  .idw_ocl_internal <- NULL
  function(x0, y0, x, y, z, p = 2.0, ...) {
    if (is.null(.idw_ocl_internal)) {
      .idw_ocl_internal <<- OpenCLeaR::oclFunction(
        signature = methods::signature(
          r_x0 = "numeric", 
          r_y0 = "numeric", 
          r_x  = "numeric", 
          r_y  = "numeric", 
          r_z  = "numeric", 
          p    = "numeric"
        ),
        kernel_file = "idw_kernel.cl", 
        interface_file = "idw_rcpp.cpp", 
        ...
      )
    }
    return(.idw_ocl_internal(x0, y0, x, y, z, p))
  }
})()
```

### Running the example

Use some randomly pregenerated `xi` and `yi` values in $[0,1]$:

``` r
xi <-
    c(0.11033510020934045, 0.53979828581213951, 0.5712338974699378,
      0.61895154695957899, 0.71485369349829853, 0.1233005786780268,
      0.3110496187582612, 0.945739162620157, 0.50002509239129722,
      0.13523049908690155, 0.86925782053731382, 0.20504961209371686,
      0.92504589096643031, 0.88675359822809696, 0.13629582524299622,
      0.78534944215789437, 0.45330341416411102, 0.13574241939932108,
      0.88522103684954345, 0.33671354013495147, 0.31927411514334381,
      0.40378281474113464, 0.47907730704173446, 0.36790182022377849,
      0.46569056762382388, 0.049892152892425656, 0.18735671159811318,
      0.98265941371209919, 0.32827406958676875, 0.1709963905159384,
      0.48825489450246096, 0.018687411677092314, 0.33948508370667696,
      0.029663375578820705, 0.86722866306081414, 0.73170759971253574,
      0.31526079680770636, 0.38645401177927852, 0.33244599052704871,
      0.089777971152216196, 0.75705560250207782, 0.60296849720180035,
      0.14539997256360948, 0.032517483457922935, 0.48376814159564674,
      0.44456952787004411, 0.060385589953511953, 0.32750602206215262,
      0.87842904729768634, 0.93060488626360893, 0.39217845699749887,
      0.15884677483700216, 0.31994760106317699, 0.30696562025696039,
      0.10781125444918871, 0.97933430341072381, 0.49690342810936272,
      0.093074671924114227, 0.21177365817129612, 0.93050074623897672,
      0.2968464067671448, 0.65321824885904789, 0.90107047790661454,
      0.9907957932446152)
yi <-
    c(0.43033322133123875, 0.39377692225389183, 0.14190889545716345,
      0.27980669634416699, 0.56482222257182002, 0.93513950542546809,
      0.35840014507994056, 0.84200718090869486, 0.72240921435877681,
      0.75073598930612206, 0.92398845218122005, 0.0023781068157404661,
      0.16042991494759917, 0.39927295129746199, 0.6753195773344487,
      0.48037201631814241, 0.53382878075353801, 0.31695015728473663,
      0.81475759018212557, 0.29221952124498785, 0.4091320913285017,
      0.090918307658284903, 0.79859663802199066, 0.35978524968959391,
      0.040487576741725206, 0.041086339857429266, 0.95443423837423325,
      0.37334124487824738, 0.80641966755501926, 0.91005900898016989,
      0.44007621286436915, 0.57633650302886963, 0.073667795164510608,
      0.16462739440612495, 0.73989077587611973, 0.475711012724787,
      0.68552095326595008, 0.95151494280435145, 0.49746448756195605,
      0.47050062660127878, 0.56019195006228983, 0.65251012053340673,
      0.27957349875941873, 0.97990758949890733, 0.64386410801671445,
      0.58257843577302992, 0.61587102594785392, 0.9251402944792062,
      0.39002289529889822, 0.2879196850117296, 0.090735964709892869,
      0.32203390402719378, 0.75827011256478727, 0.10441292962059379,
      0.71027785260230303, 0.96647738362662494, 0.20149122620932758,
      0.10848865448497236, 0.055402178782969713, 0.8297235150821507,
      0.5811977565754205, 0.47009237529709935, 0.36501412000507116,
      0.28012462728656828)
```

Calculated values from Franke function 1: 

$$ f(x,y)=\frac{3}{4}\exp
\left(-\frac{(9x-2)^{2}+(9y-2)^{2}}{4}\right)+\frac{3}{4}\exp
\left(-\frac{(9x+1)^{2}}{49}-\frac{9y+1}{10}\right)+\frac{1}{2}\exp
\left(-\frac{(9x-7)^{2}+(9y-3)^{2}}{4}\right)-\frac{1}{5}\exp
\left(-(9x-4)^{2}-(9y-7)^{2}\right) $$

at `(xi,yi)` values:

``` r
fi <-
    c(0.66703396196349263, 0.43745237092621297, 0.43284780743091933,
      0.53063044551192828, 0.28856563372859201, 0.26711209832820537,
      0.81121194451508127, 0.051691985701181477, 0.075441837499400796,
      0.31451194059983117, 0.060682217438670458, 0.85427783228748577,
      0.2755300648922186, 0.45139403218840418, 0.34406664461529252,
      0.43932595848570688, 0.30817677521819103, 0.99892905247704966,
      0.066794119694278106, 0.90471519567979464, 0.65751613888217064,
      0.68373491952429688, 0.011999690860712148, 0.68502839979600239,
      0.50547546184255721, 0.83807562521845869, 0.24803645254783765,
      0.27400864890267046, 0.17665000067307329, 0.26222882426722999,
      0.39330754052270583, 0.41846984284980998, 0.81975076898486043,
      0.89729584969335685, 0.086623044633624774, 0.45545899532067197,
      0.25383711059134573, 0.1782270067941199, 0.44485020031144856,
      0.56659955106947513, 0.29295881670811807, 0.19020457405083468,
      1.0960583671206787, 0.27152846500620853, 0.18795894193077431,
      0.26686848855535034, 0.39050233350379981, 0.20339455062701103,
      0.476343113355639, 0.38596180365908705, 0.71336249860194978,
      1.015549028195075, 0.19902542880986107, 0.95428911733407207,
      0.33544138932029749, 0.039896124805332028, 0.53974935190329465,
      0.98625723892893857, 0.96952564118935636, 0.055630228560187574,
      0.35460776764178753, 0.4243117639766259, 0.45000821385187068,
      0.25924060651283404)
```

Generate grid matrices from `xi` and `yi`

``` r
x=seq(0,1,by=0.001)
nx=length(x)
y=seq(0,1,by=0.001)
ny=length(y)
xm<- c(matrix(rep(x,ny),nrow=nx,ncol=ny,byrow=FALSE))
ym<- c(matrix(rep(y,nx),nrow=nx,ncol=ny,byrow=TRUE))
```

Finally run the OpenCL kernel:

``` r
res = idw_gpu(xm,ym,xi,yi,fi,1.0)
res = matrix(res,nx,ny)
```

Result:

``` r
image(x,y,res)
```

![Inverse Distance Interpolation](man/figures/idw_example.png "Inverse Distance Interpolation") 

### Example using `libkernel.cl`

The accompanying library `libkernel.cl` of C functions for immediate
use in your OpenCL kernels contains currently:

- R-like functions to access probability distribution functions,
  cumulative probability distribution functions, quantile functions
  and random number generators using (almost) the same call scheme as
  R. Note that these functions are also directly available via the
  namespace of this library (using a `OCL` suffix in their
  names compared to R's names). This is mainly intended to be able to
  run the unit tests which compare the `libkernel.cl` versions of
  distributions, RNGs and so with Rs output. In general this direct
  use of OpenCL versions of R functions will not gain speedups because
  GPU programming overhead will dominate the computing time.

  The list currently includes `d<distrib>`,
  `p<distrib>`,`q<distrib>`,`r<distrib>` functions with the following
  options for `<distrib>` to choose from:

  - `beta`
  - `binom`
  - `cauchy`
  - `chisq`
  - `f`
  - `gamma`
  - `geom`
  - `hyper`
  - `invgamma`
  - `lnorm`
  - `logis`
  - `mvnorm`
  - `nbinom`
  - `norm`
  - `pois`
  - `t`
  - `unif`
  - `weibull`

  And you will find R interfaces to these OpenCL-C functions under
  names like `dbetaOCL()`, `pbinomOCL()` , `qcauchyOCL()`,
  `rchisqOCL()`, ... and so on.

  Note that the RNG functions only return a single random number, so
  in OpenCL-C `int res=rbinom(20,0.5);` is in R `res <-
  rbinom(1,20,0.5)`, if you need a vector of random numbers run a for
  loop in `C` to fill your result vector manually.

- some linear algebra functions helpful for solving least squares,
  weighted least squares and generalized least squares problems. For
  an example look into the Geostatistics vignette.

## Last R CMD check result

Latest results of the included CI runners:

- [![Linux](https://img.shields.io/github/actions/workflow/status/4lge/OpenCLeaR/R-CMD-check.yaml?branch=main&job=R-CMD-check%20(ubuntu-latest)&label=Linux)](https://github.com/4lge/OpenCLeaR/actions/workflows/R-CMD-check.yaml)
- [![macOS](https://img.shields.io/github/actions/workflow/status/4lge/OpenCLeaR/R-CMD-check.yaml?branch=main&job=R-CMD-check%20(macos-latest)&label=macOS)](https://github.com/4lge/OpenCLeaR/actions/workflows/R-CMD-check.yaml)
- [![Windows](https://img.shields.io/github/actions/workflow/status/4lge/OpenCLeaR/R-CMD-check.yaml?branch=main&job=R-CMD-check%20(windows-latest)&label=Windows)](https://github.com/4lge/OpenCLeaR/actions/workflows/R-CMD-check.yaml)

## 📚 Resources

- [CMake Documentation](https://cmake.org/documentation/)
- [Rcpp Package](https://cran.r-project.org/package=Rcpp)
- [Writing R Extensions](https://cran.r-project.org/doc/manuals/r-release/R-exts.html)

## 🛠️ Getting Started

Look into the provided vignettes ...

## 🧑‍💻 Contributions

Contributions, suggestions, and issues are welcome! Feel free to open
a pull request or issue.

## 📄 License

MIT License. See `LICENSE` and `LICENSE.note` for details.
