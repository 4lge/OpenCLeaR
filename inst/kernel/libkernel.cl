// -*- c -*-
/**
 * @mainpage OpenCLeaR OpenCL C Kernel Library
 *
 * Welcome to the low-level OpenCL C mathematical, statistical, and linear algebra
 * reference for **OpenCLeaR**.
 *
 * - **Complete Function Reference:** See @ref libkernel.cl for all probability
 *   density (`d*`), cumulative distribution (`p*`), quantile (`q*`), random number
 *   generation (`r*`), and zero-allocation linear algebra solvers (`core_qr_ls_solve`,
 *   `wls_gls_fit`, `ls_poly_fit`, `rmvnorm`).
 * - **C++ Host Wrapper:** See the **Classes** tab (`Device`, `Memory`, `Kernel`)
 *   for the host-side OpenCL execution layer.
  * @note User-facing macro: call rnorm() instead (automatically injects `RNG_ARGS`).
 */

/**
 * @file libkernel.cl
 * @brief Core OpenCL C mathematical, statistical, and linear algebra library for OpenCLeaR.
 *
 * Provides R-equivalent probability distribution functions (PDF, CDF, quantile, RNG),
 * pseudo-random number generators (Mersenne Twister MT19937 and Xorshift128), and
 * single-thread linear algebra solvers (Cholesky, Householder QR, WLS/GLS, MVN) using
 * the hardware-adaptive `real` floating-point type (`float` or `double`).
 */

#ifdef __clang__
#pragma clang diagnostic ignored "-Wnan-infinity-disabled"
#endif

//  define several constants regarding float/double differences
#if defined(cl_khr_fp64) || defined(cl_amd_fp64)
#define GPGPU_EPSILON 1e-16
#define GPGPU_SAFE_MAX 1e-300
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif
#ifndef M_E
#define M_E  2.71828182845904523536
#endif
#else
#define GPGPU_EPSILON 1e-6f
#define GPGPU_SAFE_MAX 1e-35f
#ifndef M_PI
#define M_PI 3.1415926536f
#endif
#ifndef M_E
#define M_E  2.7182818285f
#endif
#endif
#if defined(cl_khr_fp64) || defined(cl_amd_fp64)
  #define REAL_MIN DBL_MIN
#else
  #define REAL_MIN FLT_MIN
#endif
// overloads for int arguments to functions working on real  arguments
__attribute__((overloadable)) static inline real lgamma(int x) { return lgamma((real)x); }
__attribute__((overloadable)) static inline real log(int x)    { return log((real)x); }
__attribute__((overloadable)) static inline real sqrt(int x)   { return sqrt((real)x); }
__attribute__((overloadable)) static inline real exp(int x)    { return exp((real)x); }
__attribute__((overloadable)) static inline real sin(int x)    { return sin((real)x); }
__attribute__((overloadable)) static inline real cos(int x)    { return cos((real)x); }
__attribute__((overloadable)) static inline real tan(int x)    { return tan((real)x); }
// LIST NEEDS TO BE CONTINUED ...


// =========================================================================
// ATOMIC ADD FOR REAL DATA (TYPE-OVERLOADED FOR FP32 & FP64)
// =========================================================================

/**
 * @brief Lock-free atomic addition for single-precision floating-point values (`float`).
 * @details Uses a Compare-And-Swap (`atomic_cmpxchg`) bit-reinterpretation loop
 *          because OpenCL 1.2 lacks native `atomic_add` for floating-point types.
 * @param source Pointer to target value in `__global` device memory.
 * @param operand Value to add atomically to `*source`.
 * @note On AMD RDNA 3.5 / Strix Halo (`__AMD__` / `__GFX11__` / `__RDNA3__`),
 *       a 64-iteration loop guard prevents wavefront CAS livelocks under extreme
 *       write contention.
 * @see Based on the standard OpenCL CAS bit-reinterpretation idiom
 *      (StackOverflow Q18950732), extended to 64-bit `double` and guarded
 *      against AMD RDNA wavefront livelocks.
 */
__attribute__((overloadable))
static inline void atomic_add_real(volatile __global float * const source, const float operand) {
    if (operand == 0.0f) return;
    uint expected, current;
    current = as_uint(*source);
#if defined(__AMD__) || defined(__GFX11__) || defined(__RDNA3__)
    int guard = 0;
    do {
        expected = current;
        current = atomic_cmpxchg((volatile __global uint *)source, expected,
                                 as_uint(as_float(expected) + operand));
    } while (current != expected && ++guard < 64);
#else
    do {
        expected = current;
        current = atomic_cmpxchg((volatile __global uint *)source, expected,
                                 as_uint(as_float(expected) + operand));
    } while (current != expected);
#endif
}

#if defined(cl_khr_fp64) || defined(cl_amd_fp64)
/**
 * @brief Lock-free atomic addition for double-precision floating-point values (`double`).
 * @param source Pointer to target value in `__global` device memory.
 * @param operand Value to add atomically to `*source`.
 */
__attribute__((overloadable))
static inline void atomic_add_real(volatile __global double * const source, const double operand) {
    if (operand == 0.0) return;
    ulong expected, current;
    current = as_ulong(*source);
#if defined(__AMD__) || defined(__GFX11__) || defined(__RDNA3__)
    int guard = 0;
    do {
        expected = current;
        current = atom_cmpxchg((volatile __global ulong *)source, expected,
                               as_ulong(as_double(expected) + operand));
    } while (current != expected && ++guard < 64);
#else
    do {
        expected = current;
        current = atom_cmpxchg((volatile __global ulong *)source, expected,
                               as_ulong(as_double(expected) + operand));
    } while (current != expected);
#endif
}
#endif


// =========================================================================
// GENERATOR-AGNOSTIC RNG-INTERFACE (INIT_RNG & RNG_ARGS)
// =========================================================================

#ifdef USE_FAST_RNG
// use XOR Shift to save memory per thread 

/**
 * @brief Initializes a 128-bit Xorshift RNG state from a 32-bit integer seed.
 *
 * Uses a MurmurHash3-style 32-bit finalizer mix to warm up the seed and prevent
 * zero-state lockup.
 *
 * @param state Pointer to a thread-private `uint4` state vector.
 * @param seed  32-bit unsigned integer seed.
 * @par References:
 *   - Marsaglia, G. (2003). "Xorshift RNGs". Journal of Statistical Software, 8(14), 1-6.
 *   - Appleby, A. (2011). MurmurHash3 32-bit finalizer constants.
 */
static inline void init_xorshift128(__private uint4* state, uint seed) {
    uint s = seed + 0x9E3779B9u;
    s = (s ^ (s >> 16)) * 0x85EBCA6Bu;
    s = (s ^ (s >> 13)) * 0xC2B2AE35u;
    uint x = (s ^ (s >> 16)) | 1u;
    uint y = x * 1664525u + 1013904223u;
    uint z = y * 1664525u + 1013904223u;
    uint w = z * 1664525u + 1013904223u;
    *state = (uint4)(x, y, z, w);
}

#define INIT_RNG(seed) \
    uint4 fast_rng_state; \
    int idx = 0; \
    init_xorshift128(&fast_rng_state, (uint)((seed) + get_global_id(0)))

/**
 * @brief Advances the Xorshift128 generator and returns a uniform variate in (0, 1).
 *
 * Applies shift parameters (11, 8, 19) from Marsaglia (2003) and maps the upper 24 bits
 * to the open interval (0, 1) to avoid exact 0.0f or 1.0f boundary issues.
 *
 * @param rng_state Pointer to the thread-private `uint4` state.
 * @return Uniform pseudo-random value in (0, 1).
 * @par References:
 *   - Marsaglia, G. (2003). "Xorshift RNGs". Journal of Statistical Software, 8(14), 1-6.
 */
static inline real rand_01(__private uint4* rng_state) {
    __private uint4* state = (__private uint4*)rng_state;
    uint t = (*state).x;
    uint s = (*state).w;
    (*state).x = (*state).y;
    (*state).y = (*state).z;
    (*state).z = s;
    t ^= t << 11;
    t ^= t >> 8;
    (*state).w = t ^ s ^ (s >> 19);
    return ((real)((*state).w >> 8) + (real)0.5f) * ((real)1.0f / (real)16777216.0f);
}

// this will be appended to the internal RNG calls 
#define RNG_PROTOTYPE __private uint4* rng_state
#define RNG_01_ARGS   rng_state
#define RNG_ARGS      &fast_rng_state

#else

// use Mersenne Twister, if we can afford the 624 elements in memory, currently the default

#define INIT_RNG(seed) \
    uint mt[624]; \
    int idx = 624; \
    mt[0] = (seed) + get_global_id(0); \
    for (int i = 1; i < 624; ++i) { \
        mt[i] = (181243 * (mt[i - 1] ^ (mt[i - 1] >> 30)) + i); \
    }


/**
 * @brief Generates a 32-bit unsigned random integer using the Mersenne Twister (MT19937).
 *
 * @param state Pointer to the state array (unused alias for `mt`).
 * @param idx   Pointer to the current index within the 624-word state buffer.
 * @param mt    Pointer to the 624-element state array.
 * @return Uniformly distributed 32-bit unsigned integer.
 * @par References:
 *   - Matsumoto, M., & Nishimura, T. (1998). "Mersenne Twister: A 623-dimensionally
 *     equidistributed uniform pseudo-random number generator". ACM Transactions on Modeling
 *     and Computer Simulation (TOMACS), 8(1), 3-30.
 */
static inline uint mt_rand(__private uint* state, __private int* idx, __private uint* mt) {
    if (*idx >= 624) {
        for (int i = 0; i < 624; ++i) {
            uint temp = mt[i] ^ (mt[(i + 1) % 624] >> 1);
            temp ^= (temp >> 1) ^ ((temp & 1) ? 0x8EB8B000 : 0);
            mt[i] = mt[(i + 397) % 624] ^ temp;
        }
        *idx = 0;
    }
    uint x = mt[*idx];
    x ^= (x >> 11);
    x ^= (x << 7) & 0x9D2C5680;
    x ^= (x << 15) & 0xEFC60000;
    x ^= (x >> 18);
    (*idx)++;
    return x;
}

// MT scaled to [0,1]
/**
 * @brief Scales a 32-bit MT19937 integer output to the interval [0, 1).
 *
 * @param idx Pointer to the current MT state index.
 * @param mt  Pointer to the 624-element MT state array.
 * @return Uniform pseudo-random value in [0, 1).
 */
static inline real rand_01(__private int* idx, __private uint* mt) {
    return (real)mt_rand(&mt[0], &idx[0], mt) / 4294967296.0f;
}

// this will be appended to the internal RNG calls 
#define RNG_PROTOTYPE __private int* idx, __private uint* mt
#define RNG_01_ARGS   &idx[0], mt
#define RNG_ARGS      &idx, mt

#endif


// Optional alias for transition period not to break older code
#define INIT_MT(seed) INIT_RNG(seed)



// =========================================================================
// CENTRAL FORWARD DECLARATIONS (prevents sequence errors)
// =========================================================================

// --- Normal Distribution ---
static inline real dnorm(real x, real mean, real sd);
static inline real pnorm(real x, real mean, real sd);
static inline real qnorm(real p, real mu, real sigma);
static inline real rnorm_internal(__private real mu, __private real sigma, RNG_PROTOTYPE);

// --- Uniform Distribution ---
static inline real dunif(real x, real min, real max);
static inline real punif(real q, real min, real max);
static inline real qunif(real p, real min, real max);
static inline real runif_internal(real min, real max, RNG_PROTOTYPE);

// --- Poisson Distribution ---
static inline real dpois(real x, real lambda);
static inline real ppois(real q, real lambda);
static inline int qpois(real p, real lambda);
static inline int rpois_internal(real lambda, RNG_PROTOTYPE);

// --- Binomial Distribution ---
static inline real dbinom(real x, int n, real p);
static inline real pbinom(real q, int n, real p);
static inline int qbinom(real prob, int n, real p);
static inline int rbinom_internal(int n, real p, RNG_PROTOTYPE);

// --- Exponential Distribution ---
static inline real dexp(real x, real rate);
static inline real pexp(real q, real rate);
static inline real qexp(real p, real rate);
static inline real rexp_internal(real rate, RNG_PROTOTYPE);

// --- Geometric Distribution ---
static inline real dgeom(real x, real prob);
static inline real pgeom(real q, real prob);
static inline int qgeom(real p, real prob);
static inline int rgeom_internal(real prob, RNG_PROTOTYPE);

// --- Negative Binomial Distribution ---
static inline real dnbinom(real x, int size, real prob);
static inline real pnbinom(real q, int size, real prob);
static inline int qnbinom(real p, int size, real prob);
static inline int rnbinom_internal(int size, real prob, RNG_PROTOTYPE);

// --- Hypergeometric Distribution ---
static inline real dhyper(real x, int m, int n, int k);
static inline real phyper(real q, int m, int n, int k);
static inline int qhyper(real p, int m, int n, int k);
static inline int rhyper_internal(int m, int n, int k, RNG_PROTOTYPE);

// --- Gamma Distribution ---
static inline real dgamma(real x, real shape, real rate);
static inline real pgamma(real q, real shape, real rate);
static inline real qgamma(real p, real shape, real rate);
static inline real rgamma_internal(real shape, real rate, RNG_PROTOTYPE);

// --- Weibull Distribution ---
static inline real dweibull(real x, real shape, real scale);
static inline real pweibull(real q, real shape, real scale);
static inline real qweibull(real p, real shape, real scale);
static inline real rweibull_internal(real shape, real scale, RNG_PROTOTYPE);

// --- Chi-Squared Distribution ---
static inline real dchisq(real x, int df);
static inline real pchisq(real q, int df);
static inline real qchisq(real p, int df);
static inline real rchisq_internal(int df, RNG_PROTOTYPE);

// --- Student-t Distribution ---
static inline real dt(real x, int df);
static inline real pt(real q, int df);
static inline real qt(real p, int df);
static inline real rt_internal(int df, RNG_PROTOTYPE);

// --- Inverse Gamma Distribution ---
static inline real dinvgamma(const real x, const real shape, const real rate);
static inline real pinvgamma(const real x, const real shape, const real rate);
static inline real qinvgamma(const real p, const real shape, const real rate);
static inline real rinvgamma_internal(const real shape, const real rate, RNG_PROTOTYPE);


// --- Beta Distribution ---
static inline real core_incomplete_beta(real x, real a, real b); 
static inline real dbeta(real x, real shape1, real shape2);
static inline real pbeta(real q, real shape1, real shape2);
static inline real qbeta(real p, real shape1, real shape2);
static inline real rbeta_internal(real shape1, real shape2, RNG_PROTOTYPE);

// --- F Distribution ---
static inline real df(real x, int df1, int df2);
static inline real pf(real q, int df1, int df2);
static inline real qf(real p, int df1, int df2);
static inline real rf_internal(int df1, int df2, RNG_PROTOTYPE);

// --- Log-Normal Distribution ---
static inline real dlnorm(real x, real meanlog, real sdlog);
static inline real plnorm(real q, real meanlog, real sdlog);
static inline real qlnorm(real p, real meanlog, real sdlog);
static inline real rlnorm_internal(real meanlog, real sdlog, RNG_PROTOTYPE);

// --- Cauchy Distribution ---
static inline real dcauchy(real x, real location, real scale);
static inline real pcauchy(real q, real location, real scale);
static inline real qcauchy(real p, real location, real scale);
static inline real rcauchy_internal(real location, real scale, RNG_PROTOTYPE);

// --- Logistic Distribution ---
static inline real dlogis(real x, real location, real scale);
static inline real plogis(real q, real location, real scale);
static inline real qlogis(real p, real location, real scale);
static inline real rlogis_internal(real location, real scale, RNG_PROTOTYPE);

// --- Model Fitting Lin-Alg Workspace ---
static inline int core_qr_ls_solve(const real *A_in, const real *b_in, int m, int n, real *x, real *R, real *qty);
static inline int generate_poly_design_matrix_safe(const real *x_data, int m, int degree, real *A_out, real *x_min_out, real *x_scale_out);
static inline int restore_original_coefficients(const real *c_norm, int degree, real x_min, real x_scale, real *a_orig, real *binom_space);
static inline int core_cholesky(const real *Sigma, int m, real *L);
static inline int wls_gls_fit(const real *A_in, const real *b_in, int m, int n, const real *Sigma, const real *weights, real *x_out, real *workspace_A_tilde, real *workspace_b_tilde, real *workspace_L, real *workspace_col, real *workspace_R, real *workspace_qty);
static inline int ls_poly_fit(const real *x_data, const real *y_data, int m, int degree, real *a_out, real *total_workspace);

// --- Multivariate Normal --- Note: it saves the lower triangle
// --- cholesky part of L without diagonale into the covariance
// --- matrix!!
__attribute__((overloadable)) static inline int core_cholesky_compact(__private real *A, int dim);
__attribute__((overloadable)) static inline int core_cholesky_compact(__global real *A, int dim);

__attribute__((overloadable)) static inline int rmvnorm_internal(__private const real *mu, __private real *Sigma_L, int dim, __private real *out_vector, RNG_PROTOTYPE);
__attribute__((overloadable)) static inline int rmvnorm_internal(__global const real *mu, __global real *Sigma_L, int dim, __global real *out_vector, RNG_PROTOTYPE);
__attribute__((overloadable)) static inline int rmvnorm_internal(__global const real *mu, __global real *Sigma_L, int dim, __private real *out_vector, RNG_PROTOTYPE);
__attribute__((overloadable)) static inline int rmvnorm_internal(__private const real *mu, __global real *Sigma_L, int dim, __private real *out_vector, RNG_PROTOTYPE);



// =========================================================================
// NORMAL DISTRIBUTION 
// =========================================================================

/**
 * @brief Probability density function (PDF) of the Normal distribution.
 *
 * @param x    Quantile at which to evaluate the density.
 * @param mean Mean parameter (@f$ \mu @f$).
 * @param sd   Standard deviation (@f$ \sigma @f$, strictly positive).
 * @return Density value f(x; @f$ \mu @f$, @f$ \sigma @f$), or 0.0 if sd is non-positive.
 */
static inline real dnorm(real x, real mean, real sd) {
  if (sd <= 0.0f) return 0.0f;
  real z = (x - mean) / sd;
  return (1.0f / (sd * sqrt(2.0f * M_PI))) * exp(-0.5f * z * z);
}

/**
 * @brief Cumulative distribution function (CDF) of the Normal distribution.
 *
 * Computed via the built-in OpenCL complementary error function `erfc` for high numerical
 * accuracy in the lower tail: @f$ \Phi @f$(z) = 0.5 * erfc(-z / sqrt(2)).
 *
 * @param x    Quantile at which to evaluate the CDF.
 * @param mean Mean parameter (@f$ \mu @f$).
 * @param sd   Standard deviation (@f$ \sigma @f$, strictly positive).
 * @return Cumulative probability P(X <= x), or 0.0 if sd is non-positive.
 * @par References:
 *   - Cody, W. J. (1969). "Rational Chebyshev approximations for the error function".
 *     Mathematics of Computation, 23(107), 631-637.
 */
static inline real pnorm(real x, real mean, real sd) {
  if (sd <= (real)0.0f) return (real)0.0f;
  real z = (x - mean) / sd;
  
  // Use the high-precision erfc function built into the OpenCL-C standard.
  return (real)0.5f * erfc(-z / sqrt((real)2.0f));
}

/**
 * @brief Quantile function (inverse CDF) of the Normal distribution.
 *
 * Uses Wichura's rational minimax approximation (Algorithm AS 241, also used in R's `qnorm`)
 * for initial estimation across central and tail regions, followed by up to 8 Newton-Raphson
 * refinement steps using `pnorm` and `dnorm`.
 *
 * @param p     Probability level in.
 * @param mu    Mean parameter (@f$ \mu @f$).
 * @param sigma Standard deviation (@f$ \sigma @f$, strictly positive).
 * @return Quantile x such that P(X <= x) = p.
 * @par References:
 *   - Wichura, M. J. (1988). "Algorithm AS 241: The Percentage Points of the Normal Distribution".
 *     Applied Statistics, 37(3), 477-484.
 */
static inline real qnorm(real p, real mu, real sigma) {
  if (sigma <= (real)0.0f) return (real)0.0f;
  if (p <= (real)0.0f) return -INFINITY;
  if (p >= (real)1.0f) return INFINITY;

  real q, r, t;

  if (p > (real)0.025f && p < (real)0.975f) {
    // 1. central region (flat behaviour)
    q = p - (real)0.5f;
    r = q * q;
    t = q * ((((((((real)-2.5490809287301226727e3f * r + 
                  (real)3.3430585583326954329e4f) * r - 
                 (real)6.7265770927008700105e4f) * r + 
                (real)4.5921953931549871457e4f) * r - 
               (real)1.3731693765509461125e4f) * r + 
              (real)1.9715909503065094404e3f) * r - 
             (real)1.3314166789178437745e2f) * r + 
            (real)3.3871328727963666080e0f) /
         ((((((((real)5.2264952788528545610e3f * r - 
              (real)2.8729085735721942674e4f) * r + 
             (real)3.9307895800092710610e4f) * r - 
            (real)2.1213794301586595851e4f) * r + 
           (real)5.3941960214247511077e3f) * r - 
          (real)6.8718700749205790830e2f) * r + 
         (real)4.2313330701600911252e1f) * r - (real)1.0f);
  } else {
    // 2. border region
    r = (p <= (real)0.025f) ? p : ((real)1.0f - p);
    t = sqrt(-(real)log(r)); 
    
    q = ((((((((real)7.4245853427844152930e-4f * t + 
               (real)2.1384464432927050751e-2f) * t + 
              (real)2.3158182032484056381e-1f) * t + 
             (real)1.2851316852056238754e0f) * t + 
            (real)3.6478483247632046050e0f) * t + 
           (real)5.7694972214606914055e0f) * t + 
          (real)4.6303378461565452959e0f) * t + 
         (real)1.4234371107496835773e0f) /
      ((((((((real)9.1798364847372227220e-3f * t + 
              (real)1.5497255561113713508e-1f) * t + 
             (real)1.1370089758332959491e0f) * t + 
            (real)4.3413143505342411516e0f) * t + 
           (real)8.7508276002690394774e0f) * t + 
          (real)9.1404456299847534446e0f) * t + 
         (real)4.7784653641792713111e0f) * t + (real)1.0f);
         
    if (p <= (real)0.025f) q = -q;
  }

  real x = mu + q * sigma;

  // 3. Newton-Raphson Loop (benefits from erfc use!)
  for (int i = 0; i < 8; ++i) {
    real pdf = dnorm(x, mu, sigma);
    if (isnan(pdf) || isinf(pdf) || pdf <= (real)GPGPU_SAFE_MAX) break;
    
    real diff = pnorm(x, mu, sigma) - p;
    x -= diff / pdf; 
  }

  return x;
}

/**
 * @brief Generates a normally distributed pseudo-random variate via the Box-Muller transform.
 *
 * Alternates between cosine and sine components based on work-item ID parity to avoid
 * caching a spare variate in thread-private memory.
 *
 * @param mu            Mean parameter (@f$ \mu @f$).
 * @param sigma         Standard deviation (@f$ \sigma @f$, strictly positive).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from N(@f$ \mu @f$, @f$ \sigma @f$^2).
 * @par References:
 *   - Box, G. E. P., & Muller, M. E. (1958). "A Note on the Generation of Random Normal
 *     Deviates". The Annals of Mathematical Statistics, 29(2), 610-611.
  * @note User-facing macro: call rnorm() instead (automatically injects `RNG_ARGS`).
 * @see rnorm()
 */
static inline real rnorm_internal(__private real mu, __private real sigma,
                                  RNG_PROTOTYPE) {
  // Since 'mt' and 'idx' are already pointers, we pass them DIRECTLY!
  real u1 = rand_01( RNG_01_ARGS );
  real u2 = rand_01( RNG_01_ARGS );
  // symmetrically mix both branches based on thread id. 
  if(get_global_id(0) % 2 == 1)
    return mu + sigma * sqrt((real)-2.0f * log(u1)) *
           cos((real)2.0f * (real)M_PI * u2);
  else
    return mu + sigma * sqrt((real)-2.0f * log(u1)) *
           sin((real)2.0f * (real)M_PI * u2); 
}
/** @brief User-facing RNG macro for rnorm() (recommended). @details Wraps rnorm_internal() and automatically injects `RNG_ARGS`. @see rnorm_internal() */
#define rnorm(mu, sigma) rnorm_internal((mu), (sigma), RNG_ARGS)


// =========================================================================
// UNIFORM DISTRIBUTION 
// =========================================================================

/**
 * @brief Probability density function (PDF) of the continuous Uniform distribution.
 *
 * @param x   Quantile at which to evaluate the density.
 * @param min Lower bound a.
 * @param max Upper bound b (must satisfy min < max).
 * @return 1 / (b - a) if a <= x <= b, otherwise 0.0.
  * @note User-facing macro: call runif() instead (automatically injects `RNG_ARGS`).
 */
static inline real dunif(real x, real min, real max) {
  if (x < min || x > max || min >= max) return (real)0.0f;
  return (real)1.0f / (max - min);
}

/**
 * @brief Cumulative distribution function (CDF) of the continuous Uniform distribution.
 *
 * @param q   Quantile at which to evaluate the CDF.
 * @param min Lower bound a.
 * @param max Upper bound b (must satisfy min < max).
 * @return Cumulative probability P(X <= q).
 */
static inline real punif(real q, real min, real max) {
  if (min >= max || q < min) return (real)0.0f;
  if (q >= max) return (real)1.0f;
  return (q - min) / (max - min);
}

/**
 * @brief Quantile function (inverse CDF) of the continuous Uniform distribution.
 *
 * @param p   Probability level in.
 * @param min Lower bound a.
 * @param max Upper bound b (must satisfy min < max).
 * @return Quantile a + p * (b - a), or NAN for invalid arguments.
 */
static inline real qunif(real p, real min, real max) {
  if (p < (real)0.0f || p > (real)1.0f || min >= max) return (real)NAN;
  return min + p * (max - min);
}

/**
 * @brief Generates a uniformly distributed pseudo-random variate on [min, max).
 *
 * @param min           Lower bound a.
 * @param max           Upper bound b (must satisfy min < max).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from U(a, b), or NAN if min >= max.
  * @note User-facing macro: call runif() instead (automatically injects `RNG_ARGS`).
 * @see runif()
 */
static inline real runif_internal(real min, real max, RNG_PROTOTYPE) {
  if (min >= max) return (real)NAN;
  // rand_01 liefert eine Zahl in [0,1)
  return min + rand_01(RNG_01_ARGS) * (max - min);
}
/** @brief User-facing RNG macro for runif() (recommended). @details Wraps runif_internal() and automatically injects `RNG_ARGS`. @see runif_internal() */
#define runif(min, max) runif_internal((min), (max), RNG_ARGS)


// =========================================================================
// POISSON DISTRIBUTION
// =========================================================================

/**
 * @brief Probability mass function (PMF) of the Poisson distribution.
 *
 * Evaluated in log-space using `lgamma(k + 1)` to prevent factorial overflow:
 * P(X = k) = exp(-@f$ \lambda @f$ + k * log(@f$ \lambda @f$) - log(k!)).
 *
 * @param x      Non-negative integer quantile k.
 * @param lambda Mean and variance parameter (@f$ \lambda @f$, non-negative).
 * @return Probability mass P(X = x), or 0.0 for non-integer or negative x.
  * @note User-facing macro: call rexp() instead (automatically injects `RNG_ARGS`).
 */
static inline real dpois(real x, real lambda) {
  if (lambda < (real)0.0f || x < (real)0.0f) return (real)0.0f;
  // Note: Internally uses our math.cl helper functions (e.g. lgamma or exp/pow)
  // For discrete values, x should be an integer.
  real k = floor(x);
  if (k != x) return (real)0.0f;
  
  // Alternative use via log scale to avoid overflows: exp(-lambda + k*log(lambda) - lgamma(k + 1))
  return exp(-lambda + k * log(lambda) - lgamma(k + (real)1.0f));
}

/**
 * @brief Cumulative distribution function (CDF) of the Poisson distribution.
 *
 * Computes the lower tail sum \sum_{i=0}^{\lfloor q \rfloor} P(X = i) directly in log-space.
 *
 * @param q      Quantile threshold.
 * @param lambda Mean parameter (@f$ \lambda @f$, non-negative).
 * @return Cumulative probability P(X <= q).
 */
static inline real ppois(real q, real lambda) {
  if (lambda < (real)0.0f) return (real)0.0f;
  if (q < (real)0.0f) return (real)0.0f;
  
  // Use the incomplete gamma function (regularized gamma Q or P) if available,
  // or a classic iterative loop for small/medium lambdas:
  real k = floor(q);
  real sum = (real)0.0f;
  for (int i = 0; i <= (int)k; ++i) {
    sum += exp(-lambda + (real)i * log(lambda) - lgamma((real)i + (real)1.0f));
  }
  return sum;
}

/**
 * @brief Quantile function (inverse CDF) of the Poisson distribution.
 *
 * Uses sequential upward summation of PMF terms via the recurrence
 * p_k = p_{k-1} * (@f$ \lambda @f$ / k) until the cumulative sum reaches p - @f$ \epsilon @f$.
 *
 * @param p      Probability level in.
 * @param lambda Mean parameter (@f$ \lambda @f$, non-negative).
 * @return Smallest integer k such that P(X <= k) >= p, or -1 for invalid inputs.
 */
static inline int qpois(real p, real lambda) {
  if (p < (real)0.0f || p > (real)1.0f || lambda < (real)0.0f) return -1;
  if (p == (real)0.0f) return 0;
  
  real term = exp(-lambda);
  real sum = term;
  int k = 0;
  real epsilon =  GPGPU_EPSILON; 

  while (k < 100000) {
    if (sum >= (p - epsilon)) {
      return k;
    }
    k++;
    term *= lambda / (real)k;
    sum += term;
  }
  return k;
}

/**
 * @brief Generates a Poisson-distributed pseudo-random integer using Knuth's algorithm.
 *
 * Multiplies independent U(0, 1) variates until the product falls below exp(-@f$ \lambda @f$).
 * Complexity is O(@f$ \lambda @f$); capped at 100,000 iterations as a GPU loop guard.
 *
 * @param lambda        Mean parameter (@f$ \lambda @f$, non-negative).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random integer draw from Pois(@f$ \lambda @f$).
 * @par References:
 *   - Knuth, D. E. (1997). The Art of Computer Programming, Volume 2: Seminumerical
 *     Algorithms (3rd ed.). Addison-Wesley, Section 3.4.1, Algorithm Q.
  * @note User-facing macro: call rpois() instead (automatically injects `RNG_ARGS`).
 * @see rpois()
 */
static inline int rpois_internal(real lambda, RNG_PROTOTYPE) {
  if (lambda < (real)0.0f) return (real)NAN;
  
  // Einfache Knuth-Methode für die Simulation
  real L = exp(-lambda);
  int k = 0;
  real p = (real)1.0f;
  
  do {
    k++;
    p *= rand_01(RNG_01_ARGS);
  } while (p > L && k < 100000);
  
  return k - 1;
}

// The macro hides the MT variables again
/** @brief User-facing RNG macro for rpois() (recommended). @details Wraps rpois_internal() and automatically injects `RNG_ARGS`. @see rpois_internal() */
#define rpois(lambda) rpois_internal((lambda), RNG_ARGS)

// =========================================================================
// BINOMIAL DISTRIBUTION
// =========================================================================

/**
 * @brief Probability mass function (PMF) of the Binomial distribution.
 *
 * Evaluates @f$ \choose{n}{k} @f$ p^k (1-p)^{n-k} in log-space using `lgamma` to prevent
 * integer and floating-point overflow for large n.
 *
 * @param x Non-negative integer number of successes k.
 * @param n Number of independent Bernoulli trials (non-negative integer).
 * @param p Probability of success on each trial in.
 * @return Probability mass P(X = x), or 0.0 for invalid or non-integer arguments.
 */
static inline real dbinom(real x, int n, real p) {
  if (p < (real)0.0f || p > (real)1.0f || n < 0) return (real)0.0f;
  int k = floor(x);
  if (k < 0 || k > n || k != x) return (real)0.0f;
  if (p == (real)0.0f) return (k == 0) ? (real)1.0f : (real)0.0f;
  if (p == (real)1.0f) return (k == n) ? (real)1.0f : (real)0.0f;
  
  // n! / (k! * (n-k)!) via lgamma:
  real log_bin_coeff = lgamma(n + (real)1.0f) - (lgamma(k + (real)1.0f) + lgamma(n - k + (real)1.0f));
  return exp(log_bin_coeff + k * log(p) + (n - k) * log((real)1.0f - p));
}

/**
 * @brief Cumulative distribution function (CDF) of the Binomial distribution.
 *
 * Computes the lower tail sum \sum_{i=0}^{\lfloor q \rfloor} @f$ \binom{n}{i} @f$ p^i (1-p)^{n-i}.
 *
 * @param q Quantile threshold.
 * @param n Number of trials (non-negative integer).
 * @param p Success probability in.
 * @return Cumulative probability P(X <= q).
 */
static inline real pbinom(real q, int n, real p) {
  if (p < (real)0.0f || p > (real)1.0f || n < 0) return (real)0.0f;
  if (q < (real)0.0f) return (real)0.0f;
  if (q >= n) return (real)1.0f;
  
  real k_max = floor(q);
  real sum = (real)0.0f;
  for (int i = 0; i <= (int)k_max; ++i) {
    sum += dbinom((real)i, n, p);
  }
  return sum;
}

/**
 * @brief Quantile function (inverse CDF) of the Binomial distribution.
 *
 * Performs sequential upward summation of `dbinom` terms until the cumulative
 * probability reaches or exceeds `prob`.
 *
 * @param prob Probability level in.
 * @param n    Number of trials (non-negative integer).
 * @param p    Success probability in.
 * @return Smallest integer k such that P(X <= k) >= prob.
 */
static inline int qbinom(real prob, int n, real p) {
  if (prob < (real)0.0f || prob > (real)1.0f || p < (real)0.0f || p > (real)1.0f || n < 0) return (real)NAN;
  if (prob == (real)0.0f) return (real)0.0f;
  if (prob == (real)1.0f) return n;
  
  real sum = (real)0.0f;
  int k = 0;
  while (k <= n) {
    sum += dbinom((real)k, n, p);
    if (sum >= prob) return (real)k;
    k++;
  }
  return n;
}

/**
 * @brief Generates a Binomial pseudo-random integer via direct Bernoulli trial simulation.
 *
 * Simulates `n` independent Bernoulli(p) trials using uniform variates and counts
 * the number of successes. Complexity is O(n).
 *
 * @param n             Number of trials (non-negative integer).
 * @param p             Probability of success in.
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Number of successes in {0, ..., n}.
 * @par References:
 *   - Devroye, L. (1986). Non-Uniform Random Variate Generation. Springer-Verlag,
 *     Chapter 10, Section 4 (Waiting Time / Bernoulli Sum Method).
  * @note User-facing macro: call rbinom() instead (automatically injects `RNG_ARGS`).
 * @see rbinom()
 */
static inline int rbinom_internal(int n, real p, RNG_PROTOTYPE) {
  if (p < (real)0.0f || p > (real)1.0f || n < 0) return (real)NAN;
  
  int successes = 0;
  
  // For small to medium n we directly simulate the individual tests (Bernoulli)
  for (int i = 0; i < n; ++i) {
    if (rand_01(RNG_01_ARGS) <= p) {
      successes++;
    }
  }
  return successes;
}

/** @brief User-facing RNG macro for rbinom() (recommended). @details Wraps rbinom_internal() and automatically injects `RNG_ARGS`. @see rbinom_internal() */
#define rbinom(size, prob) rbinom_internal((size), (prob), RNG_ARGS)

// =========================================================================
// EXPONENTIAL DISTRIBUTION
// =========================================================================

/**
 * @brief Probability density function (PDF) of the Exponential distribution.
 *
 * @param x    Quantile at which to evaluate the density (non-negative).
 * @param rate Rate parameter (@f$ \lambda @f$, strictly positive).
 * @return Density @f$ \lambda @f$ * exp(-@f$ \lambda @f$ * x), or 0.0 if x is negative or rate is non-positive.
 */
static inline real dexp(real x, real rate) {
  if (rate <= (real)0.0f || x < (real)0.0f) return (real)0.0f;
  return rate * exp(-rate * x);
}

/**
 * @brief Cumulative distribution function (CDF) of the Exponential distribution.
 *
 * @param q    Quantile at which to evaluate the CDF.
 * @param rate Rate parameter (@f$ \lambda @f$, strictly positive).
 * @return Cumulative probability 1 - exp(-@f$ \lambda @f$ * q) for non-negative q, else 0.0.
 */
static inline real pexp(real q, real rate) {
  if (rate <= (real)0.0f || q < (real)0.0f) return (real)0.0f;
  return (real)1.0f - exp(-rate * q);
}

/**
 * @brief Quantile function (inverse CDF) of the Exponential distribution.
 *
 * @param p    Probability level in.
 * @param rate Rate parameter (@f$ \lambda @f$, strictly positive).
 * @return Quantile -log(1 - p) / @f$ \lambda @f$.
 */
static inline real qexp(real p, real rate) {
  if (p < (real)0.0f || p > (real)1.0f || rate <= (real)0.0f) return (real)NAN;
  if (p == (real)1.0f) return (real)INFINITY;
  return -log((real)1.0f - p) / rate;
}

/**
 * @brief Generates an Exponentially distributed pseudo-random variate via inverse transform sampling.
 *
 * Uses -log(1 - U) / @f$ \lambda @f$ where U ~ U(0, 1) so that 1 - U lies in (0, 1], preventing log(0).
 *
 * @param rate          Rate parameter (@f$ \lambda @f$, strictly positive).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from Exp(@f$ \lambda @f$).
 * @par References:
 *   - Devroye, L. (1986). Non-Uniform Random Variate Generation. Springer-Verlag,
 *     Chapter 2, Section 2 (Inversion Method).
  * @note User-facing macro: call rexp() instead (automatically injects `RNG_ARGS`).
 * @see rexp()
 */
static inline real rexp_internal(real rate, RNG_PROTOTYPE) {
  if (rate <= (real)0.0f) return (real)NAN;
  // Since rand_01 is in [0,1), 1.0 - u is in (0,1], making log() safe against -Inf
  real u = rand_01(RNG_01_ARGS);
  return -log((real)1.0f - u) / rate;
}

/** @brief User-facing RNG macro for rexp() (recommended). @details Wraps rexp_internal() and automatically injects `RNG_ARGS`. @see rexp_internal() */
#define rexp(rate) rexp_internal((rate), RNG_ARGS)

// =========================================================================
// GEOMETRIC DISTRIBUTION
// =========================================================================

/**
 * @brief Probability mass function (PMF) of the Geometric distribution.
 *
 * Models the number of failures k before the first success: P(X = k) = p * (1 - p)^k.
 * Evaluated via `exp(k * log(1 - p))` for numerical stability.
 *
 * @param x    Non-negative integer number of failures k.
 * @param prob Probability of success on each trial in (0, 1].
 * @return Probability mass P(X = x), or 0.0 for invalid or non-integer arguments.
  * @note User-facing macro: call rgamma() instead (automatically injects `RNG_ARGS`).
 */
static inline real dgeom(real x, real prob) {
  if (prob <= (real)0.0f || prob > (real)1.0f || x < (real)0.0f) return (real)0.0f;
  real k = floor(x);
  if (k != x) return (real)0.0f;
  if (prob == (real)1.0f) return (k == (real)0.0f) ? (real)1.0f : (real)0.0f;
  
  return prob * exp(k * log((real)1.0f - prob));
}

/**
 * @brief Cumulative distribution function (CDF) of the Geometric distribution.
 *
 * Computes P(X <= q) = 1 - (1 - p)^{\lfloor q \rfloor + 1}.
 *
 * @param q    Quantile threshold.
 * @param prob Probability of success on each trial in (0, 1].
 * @return Cumulative probability P(X <= q).
 */
static inline real pgeom(real q, real prob) {
  if (prob <= (real)0.0f || prob > (real)1.0f) return (real)0.0f;
  if (q < (real)0.0f) return (real)0.0f;
  if (prob == (real)1.0f) return (real)1.0f;
  
  real k = floor(q);
  return (real)1.0f - exp((k + (real)1.0f) * log((real)1.0f - prob));
}

/**
 * @brief Quantile function (inverse CDF) of the Geometric distribution.
 *
 * Uses R's exact analytical inversion formula `ceil(log(1 - p) / log(1 - prob) - eps) - 1`,
 * subtracting `GPGPU_EPSILON` to guard against floating-point rounding upward on exact
 * integer boundaries.
 *
 * @param p    Probability level in.
 * @param prob Probability of success on each trial in (0, 1].
 * @return Smallest integer k such that P(X <= k) >= p, or -1 for invalid arguments.
 * @par References:
 *   - R Core Team. R `src/nmath/qgeom.c` discrete inversion formula.
 */
static inline int qgeom(real p, real prob) {
  if (p < (real)0.0f || p > (real)1.0f || prob <= (real)0.0f || prob > (real)1.0f) return -1;
  if (p == (real)0.0f) return 0;
  if (p == (real)1.0f) return 2147483647; // INT_MAX for p = 1
  if (prob == (real)1.0f) return 0;

  // THE ORIGINAL R-CORE ALGORITHM (From src/nmath/qgeom.c):
  // R uses: ceil(log(1 - p) / log(1 - prob) - 1e-7) - 1;
  // The subtracted GPGPU_EPSILON prevents exact integer boundaries 
  // incorrectly rounded up due to GPU bit inaccuracies.
  
  real num = log((real)1.0f - p);
  real denom = log((real)1.0f - prob);
  
  int q = (int)ceil(num / denom - GPGPU_EPSILON) - 1;
  
  return q < 0 ? 0 : q;
}

/**
 * @brief Generates a Geometrically distributed pseudo-random integer via inverse transform.
 *
 * Evaluates floor(log(1 - U) / log(1 - prob)) where U ~ U(0, 1), simulating the number of
 * failures preceding the first success.
 *
 * @param prob          Probability of success on each trial in (0, 1].
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random integer draw from Geom(prob).
 * @par References:
 *   - Devroye, L. (1986). Non-Uniform Random Variate Generation. Springer-Verlag,
 *     Chapter 10, Section 2.1 (Geometric Variates by Truncation of Exponential).
  * @note User-facing macro: call rgeom() instead (automatically injects `RNG_ARGS`).
 * @see rgeom()
 */
static inline int rgeom_internal(real prob, RNG_PROTOTYPE) {
  if (prob <= (real)0.0f || prob > (real)1.0f) return (real)NAN;
  if (prob == (real)1.0f) return (real)0.0f;
  
  real u = rand_01(RNG_01_ARGS);
  // floor(log(1-u) / log(1-prob)) simulates exactly the number of failures
  return (int)(floor(log((real)1.0f - u) / log((real)1.0f - prob)));
}

// 🎯 The macro hides the MT variables for the kernel call
/** @brief User-facing RNG macro for rgeom() (recommended). @details Wraps rgeom_internal() and automatically injects `RNG_ARGS`. @see rgeom_internal() */
#define rgeom(prob) rgeom_internal((prob), RNG_ARGS)


// =========================================================================
// NEGATIVE BINOMIAL DISTRIBUTION
// =========================================================================

/**
 * @brief Probability mass function (PMF) of the Negative Binomial distribution.
 *
 * Models the number of failures k before `size` successes occur:
 * P(X = k) = @f$ \frac{\Gamma(k + r)}{\Gamma(k + 1)\Gamma(r)} @f$ p^r (1 - p)^k,
 * evaluated in log-space via `lgamma`.
 *
 * @param x    Non-negative integer number of failures k.
 * @param size Target number of successful trials r (strictly positive).
 * @param prob Probability of success on each trial in (0, 1].
 * @return Probability mass P(X = x), or 0.0 for invalid or non-integer arguments.
 */
static inline real dnbinom(real x, int size, real prob) {
  if (prob <= (real)0.0f || prob > (real)1.0f || size <= 0 || x < (real)0.0f) return (real)0.0f;
  real k = floor(x);
  if (k != x) return (real)0.0f;
  
  // Gamma(k + size) / (Gamma(k + 1) * Gamma(size)) * prob^size * (1-prob)^k via lgamma
  real log_bin_coeff = lgamma(k + size) - (lgamma(k + (real)1.0f) + lgamma(size));
  return exp(log_bin_coeff + size * log(prob) + k * log((real)1.0f - prob));
}

/**
 * @brief Cumulative distribution function (CDF) of the Negative Binomial distribution.
 *
 * Computes the lower tail sum \sum_{i=0}^{\lfloor q \rfloor} P(X = i).
 *
 * @param q    Quantile threshold.
 * @param size Target number of successes r (strictly positive).
 * @param prob Probability of success in (0, 1].
 * @return Cumulative probability P(X <= q).
 */
static inline real pnbinom(real q, int size, real prob) {
  if (prob <= (real)0.0f || prob > (real)1.0f || size <= 0) return (real)0.0f;
  if (q < (real)0.0f) return (real)0.0f;
  
  real k_max = floor(q);
  real sum = (real)0.0f;
  for (int i = 0; i <= (int)k_max; ++i) {
    sum += dnbinom((real)i, size, prob);
  }
  return sum;
}

/**
 * @brief Quantile function (inverse CDF) of the Negative Binomial distribution.
 *
 * Uses sequential upward summation of `dnbinom` terms until the cumulative sum reaches `p`,
 * bounded at 100,000 iterations as a GPU safety guard.
 *
 * @param p    Probability level in.
 * @param size Target number of successes r (strictly positive).
 * @param prob Probability of success in (0, 1].
 * @return Smallest integer k such that P(X <= k) >= p.
 */
static inline int qnbinom(real p, int size, real prob) {
  if (p < (real)0.0f || p > (real)1.0f || prob <= (real)0.0f || prob > (real)1.0f || size <= 0) return (real)NAN;
  if (p == (real)0.0f) return (real)0.0f;
  if (p == (real)1.0f) return (real)INFINITY;
  
  real sum = (real)0.0f;
  int k = 0;
  while (k < 100000) { // Safety guard against infinite loops
    sum += dnbinom((real)k, size, prob);
    if (sum >= p) return (real)k;
    k++;
  }
  return k;
}

/**
 * @brief Generates a Negative Binomial pseudo-random integer via sequential CDF inversion.
 *
 * Draws U ~ U(0, 1) and accumulates `dnbinom` probabilities until the sum reaches U.
 *
 * @param size          Target number of successes r (strictly positive).
 * @param prob          Probability of success in (0, 1].
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random integer draw from NBinom(size, prob).
 * @par References:
 *   - Devroye, L. (1986). Non-Uniform Random Variate Generation. Springer-Verlag,
 *     Chapter 3, Section 2 (Sequential Inversion for Discrete Distributions).
  * @note User-facing macro: call rnbinom() instead (automatically injects `RNG_ARGS`).
 * @see rnbinom()
 */
static inline int rnbinom_internal(int size, real prob, RNG_PROTOTYPE) {
  if (prob <= (real)0.0f || prob > (real)1.0f || size <= 0) return (real)NAN;
  
  real u = rand_01(RNG_01_ARGS);
  real sum = (real)0.0f;
  int k = 0;
  while (k < 100000) {
    sum += dnbinom((real)k, size, prob);
    if (sum >= u) return (real)k;
    k++;
  }
  return k;
}

/** @brief User-facing RNG macro for rnbinom() (recommended). @details Wraps rnbinom_internal() and automatically injects `RNG_ARGS`. @see rnbinom_internal() */
#define rnbinom(size, prob) rnbinom_internal((size), (prob), RNG_ARGS)

// =========================================================================
// HYPERGEOMETRIC DISTRIBUTION
// =========================================================================

/**
 * @brief Probability mass function (PMF) of the Hypergeometric distribution.
 *
 * Models the probability of drawing x white balls in k draws without replacement
 * from an urn containing m white and n black balls:
 * P(X = x) = @f$ \frac{\binom{m}{x} @f$@f$ \binom{n}{k-x} @f$}{@f$ \binom{m+n}{k} @f$},
 * evaluated via `lgamma` to prevent combinatorial overflow.
 *
 * @param x Non-negative integer number of white balls drawn.
 * @param m Number of white balls in the urn (non-negative).
 * @param n Number of black balls in the urn (non-negative).
 * @param k Number of balls drawn from the urn (0 <= k <= m + n).
 * @return Probability mass P(X = x), or 0.0 outside the valid support.
 */
static inline real dhyper(real x, int m, int n, int k) {
  real x_floor = floor(x);
  if (x_floor != x || x < (real)0.0f || x > m || x > k || (k - x) > n) return (real)0.0f;
  
  // dhyper = [choose(m, x) * choose(n, k - x)] / choose(m + n, k) via lgamma
  real log_c_m_x = lgamma(m + (real)1.0f) - (lgamma(x + (real)1.0f) + lgamma(m - x + (real)1.0f));
  real log_c_n_kx = lgamma(n + (real)1.0f) - (lgamma(k - x + (real)1.0f) + lgamma(n - (k - x) + (real)1.0f));
  real log_c_mn_k = lgamma(m + n + (real)1.0f) - (lgamma(k + (real)1.0f) + lgamma(m + n - k + (real)1.0f));
  
  return exp(log_c_m_x + log_c_n_kx - log_c_mn_k);
}

/**
 * @brief Cumulative distribution function (CDF) of the Hypergeometric distribution.
 *
 * Computes the lower tail sum \sum_{i=0}^{\min(\lfloor q \rfloor, m, k)} P(X = i).
 *
 * @param q Quantile threshold.
 * @param m Number of white balls in the urn.
 * @param n Number of black balls in the urn.
 * @param k Number of balls drawn.
 * @return Cumulative probability P(X <= q).
 */
static inline real phyper(real q, int m, int n, int k) {
  if (q < (real)0.0f) return (real)0.0f;
  real x_max = floor(q);
  real sum = (real)0.0f;
  int upper_bound = (int)(x_max < m ? (x_max < k ? x_max : k) : (m < k ? m : k));
  
  for (int i = 0; i <= upper_bound; ++i) {
    sum += dhyper((real)i, m, n, k);
  }
  return sum;
}

/**
 * @brief Quantile function (inverse CDF) of the Hypergeometric distribution.
 *
 * Performs sequential upward summation of `dhyper` terms until the cumulative
 * probability reaches or exceeds `p`.
 *
 * @param p Probability level in.
 * @param m Number of white balls in the urn.
 * @param n Number of black balls in the urn.
 * @param k Number of balls drawn.
 * @return Smallest integer x such that P(X <= x) >= p.
 */
static inline int qhyper(real p, int m, int n, int k) {
  if (p < (real)0.0f || p > (real)1.0f) return (real)NAN;
  if (p == (real)0.0f) return (real)0.0f;
  
  real sum = (real)0.0f;
  int upper_bound = (int)(m < k ? m : k);
  for (int i = 0; i <= upper_bound; ++i) {
    sum += dhyper((real)i, m, n, k);
    if (sum >= p) return (real)i;
  }
  return upper_bound;
}

/**
 * @brief Generates a Hypergeometric pseudo-random integer via direct urn sampling.
 *
 * Simulates k sequential draws without replacement by updating the remaining white
 * (m) and black (n) ball counts at each step. Complexity is O(k).
 *
 * @param m             Number of white balls in the urn.
 * @param n             Number of black balls in the urn.
 * @param k             Number of balls drawn.
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Number of white balls drawn in {max(0, k - n), ..., min(m, k)}.
 * @par References:
 *   - Devroye, L. (1986). Non-Uniform Random Variate Generation. Springer-Verlag,
 *     Chapter 10, Section 6.1 (Direct Urn Simulation for Hypergeometric Variates).
  * @note User-facing macro: call rhyper() instead (automatically injects `RNG_ARGS`).
 * @see rhyper()
 */
static inline int rhyper_internal(int m, int n, int k, RNG_PROTOTYPE) {
  int successes = 0;
  
  for (int i = 0; i < k; ++i) {
    real p = (real)m / (real)(m + n);
    if (rand_01(RNG_01_ARGS) <= p) {
      successes++;
      m--;
    } else {
      n--;
    }
  }
  return successes;
}

/** @brief User-facing RNG macro for rhyper() (recommended). @details Wraps rhyper_internal() and automatically injects `RNG_ARGS`. @see rhyper_internal() */
#define rhyper(m, n, k) rhyper_internal((m), (n), (k), RNG_ARGS)

// =========================================================================
// GAMMA DISTRIBUTION
// =========================================================================

/**
 * @brief Probability density function (PDF) of the Gamma distribution (shape-rate parameterization).
 *
 * Evaluates f(x; @f$ \alpha @f$, @f$ \beta @f$) = @f$ \frac{\beta^\alpha}{\Gamma(\alpha)} @f$ x^{@f$ \alpha @f$ - 1} e^{-@f$ \beta @f$ x}
 * in log-space via `lgamma` to prevent numerical overflow.
 *
 * @param x     Quantile at which to evaluate the density (non-negative).
 * @param shape Shape parameter @f$ \alpha @f$ (strictly positive).
 * @param rate  Rate parameter @f$ \beta @f$ (strictly positive, inverse scale).
 * @return Density value f(x; @f$ \alpha @f$, @f$ \beta @f$).
 */
static inline real dgamma(real x, real shape, real rate) {
  if (shape <= (real)0.0f || rate <= (real)0.0f || x < (real)0.0f) return (real)0.0f;
  if (x == (real)0.0f) {
    if (shape < (real)1.0f) return (real)INFINITY;
    if (shape == (real)1.0f) return rate;
    return (real)0.0f;
  }
  // rate^shape * x^(shape-1) * exp(-rate * x) / Gamma(shape) via Log-Skala
  real log_density = shape * log(rate) + (shape - (real)1.0f) * log(x) - (rate * x) - lgamma(shape);
  return exp(log_density);
}

/**
 * @brief Cumulative distribution function (CDF) of the Gamma distribution.
 *
 * Computes the regularized lower incomplete gamma function P(@f$ \alpha @f$, @f$ \beta @f$ q) using
 * power series expansion: P(a, x) = e^{-x} x^a \sum_{k=0}^{\infty} @f$ \frac{x^k}{\Gamma(a + k + 1)} @f$.
 *
 * @param q     Quantile threshold.
 * @param shape Shape parameter @f$ \alpha @f$ (strictly positive).
 * @param rate  Rate parameter @f$ \beta @f$ (strictly positive).
 * @return Cumulative probability P(X <= q).
 * @par References:
 *   - Abramowitz, M., & Stegun, I. A. (1964). Handbook of Mathematical Functions with Formulas,
 *     Graphs, and Mathematical Tables. National Bureau of Standards, Eq. 6.5.29.
 */
static inline real pgamma(real q, real shape, real rate) {
  if (shape <= (real)0.0f || rate <= (real)0.0f) return (real)0.0f;
  if (q <= (real)0.0f) return (real)0.0f;

  // Uses the scaled value x = q * rate
  real x = q * rate;
  real gln = lgamma(shape);

  if (x < shape + (real)1.0f) {
    // Power series representation for x < a + 1
    real ap = shape;
    real del = (real)1.0f / shape;
    real sum = del;
    for (int n = 1; n <= 200; ++n) {
      ap += (real)1.0f;
      del *= x / ap;
      sum += del;
      if (fabs(del) < fabs(sum) * (real)GPGPU_EPSILON) {
        return sum * exp(-x + shape * log(x) - gln);
      }
    }
    return sum * exp(-x + shape * log(x) - gln);
  } else {
    // Continued fraction representation (Modified Lentz's method) for x >= a + 1
    real safe_min = (real)GPGPU_SAFE_MAX;
    if (safe_min < (real)1e-30f) safe_min = (real)1e-30f;
    real b = x + (real)1.0f - shape;
    real c = (real)1.0f / safe_min;
    real d = (real)1.0f / b;
    real h = d;
    for (int i = 1; i <= 200; ++i) {
      real an = -(real)i * ((real)i - shape);
      b += (real)2.0f;
      d = an * d + b;
      if (fabs(d) < safe_min) d = safe_min;
      c = b + an / c;
      if (fabs(c) < safe_min) c = safe_min;
      d = (real)1.0f / d;
      real del = d * c;
      h *= del;
      if (fabs(del - (real)1.0f) < (real)GPGPU_EPSILON) break;
    }
    real q_upper = exp(-x + shape * log(x) - gln) * h;
    real p_lower = (real)1.0f - q_upper;
    if (p_lower < (real)0.0f) p_lower = (real)0.0f;
    if (p_lower > (real)1.0f) p_lower = (real)1.0f;
    return p_lower;
  }
}

/**
 * @brief Quantile function (inverse CDF) of the Gamma distribution.
 *
 * Computes an initial guess via the Wilson-Hilferty cube-root normal transformation
 * followed by up to 10 Newton-Raphson iterations using `pgamma` and `dgamma`.
 *
 * @param p     Probability level in.
 * @param shape Shape parameter @f$ \alpha @f$ (strictly positive).
 * @param rate  Rate parameter @f$ \beta @f$ (strictly positive).
 * @return Quantile x such that P(X <= x) = p.
 * @par References:
 *   - Wilson, E. B., & Hilferty, M. M. (1931). "The Distribution of Chi-Square".
 *     Proceedings of the National Academy of Sciences, 17(12), 684-688.
 */
static inline real qgamma(real p, real shape, real rate) {
  if (p < (real)0.0f || p > (real)1.0f || shape <= (real)0.0f || rate <= (real)0.0f) return (real)NAN;
  if (p == (real)0.0f) return (real)0.0f;
  if (p == (real)1.0f) return (real)INFINITY;
  
  // First rough estimate (Wilson-Hilferty transformation)
  real d = (real)1.0f / ((real)9.0f * shape);
  real v = (real)1.0f - d + qnorm(p, (real)0.0f, (real)1.0f) * sqrt(d);
  real guess = shape * v * v * v / rate;
  if (guess <= (real)0.0f) guess = (real)GPGPU_SAFE_MAX;
  
  // Newton-Raphson refinement loop
  for (int i = 0; i < 25; ++i) {
    real error = pgamma(guess, shape, rate) - p;
    if (fabs(error) <= fabs(p) * (real)GPGPU_EPSILON) break;
    real deriv = dgamma(guess, shape, rate);
    if (deriv <= (real)0.0f || !isfinite(deriv)) break;
    real step = error / deriv;
    real next_guess = guess - step;
    if (next_guess <= (real)0.0f || !isfinite(next_guess)) guess *= (real)0.5f;
    else guess = next_guess;
  }
  return guess;
}

/**
 * @brief Generates a Gamma-distributed pseudo-random variate via the Marsaglia-Tsang method.
 *
 * Uses Marsaglia & Tsang's (2000) squeeze acceptance-rejection transformation for shape >= 1.
 * For shape below 1, applies the recursion-free Ahrens-Dieter shape boost (@f$ \alpha @f$ + 1) scaled
 * by U^{1/@f$ \alpha @f$} to adhere to OpenCL C's no-recursion constraint.
 *
 * @param shape         Shape parameter @f$ \alpha @f$ (strictly positive).
 * @param rate          Rate parameter @f$ \beta @f$ (strictly positive).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from Gamma(@f$ \alpha @f$, @f$ \beta @f$).
 * @par References:
 * -  Marsaglia, G., & Tsang, W. W. (2000). "A Simple Method for Generating Gamma Variables".
 *    ACM Transactions on Mathematical Software (TOMS), 26(3), 363-372.
 * -  Ahrens, J. H., & Dieter, U. (1974). "Computer methods for sampling from gamma, beta,
 *    Poisson and binomial distributions". Computing, 12(3), 223-246.
  * @note User-facing macro: call rgamma() instead (automatically injects `RNG_ARGS`).
 * @see rgamma()
 */
static inline real rgamma_internal(real shape, real rate, RNG_PROTOTYPE) {
  if (shape <= (real)0.0f || rate <= (real)0.0f) return (real)NAN;
  
  real d_shape = shape;
  real scale = (real)1.0f / rate;
  real adjustment = (real)1.0f;

  //  recursion-free Ahrens-Dieter step for shape < 1
  if (d_shape < (real)1.0f) {
    real u = rand_01(RNG_01_ARGS);
    if (u <= (real)0.0f) u = (real)GPGPU_SAFE_MAX;
    adjustment = pow(u, (real)1.0f / d_shape);
    d_shape += (real)1.0f; // Switches to the Marsaglia-Tsang base
  }
  
  real d = d_shape - (real)0.3333333f;
  real c = (real)1.0f / sqrt((real)9.0f * d);
  int safety_guard = 0;

  while (1) {
    if (safety_guard++ > 500) {
      return d * scale * adjustment; 
    }
    
    real u1 = rand_01(RNG_01_ARGS);
    real u2 = rand_01(RNG_01_ARGS);
    if (u1 <= (real)0.0f) u1 = (real)GPGPU_SAFE_MAX;
    
    real z = sqrt((real)-2.0f * log(u1)) * cos((real)2.0f * (real)M_PI * u2);
    
    // Guard against NaNs from Box-Muller
    if (isnan(z) || isinf(z)) continue;

    real v = (real)1.0f + c * z;
    if (v <= (real)0.0f || isnan(v) || isinf(v)) continue;
    
    v = v * v * v;
    real u = rand_01(RNG_01_ARGS);
    if (u <= (real)0.0f) u = (real)GPGPU_SAFE_MAX;
    
    if (u < (real)1.0f - (real)0.0331f * z * z * z * z) {
      return d * v * scale * adjustment;
    }
    if (log(u) < (real)0.5f * z * z + d * ((real)1.0f - v + log(v))) {
      return d * v * scale * adjustment;
    }
  }
}

/** @brief User-facing RNG macro for rgamma() (recommended). @details Wraps rgamma_internal() and automatically injects `RNG_ARGS`. @see rgamma_internal() */
#define rgamma(shape, rate) rgamma_internal((shape), (rate), RNG_ARGS)

// =========================================================================
// WEIBULL DISTRIBUTION
// =========================================================================

/**
 * @brief Probability density function (PDF) of the Weibull distribution.
 *
 * Evaluates f(x; k, @f$ \lambda @f$) = (k / @f$ \lambda @f$) * (x / @f$ \lambda @f$)^{k - 1} * exp(-(x / @f$ \lambda @f$)^k).
 *
 * @param x     Quantile at which to evaluate the density (non-negative).
 * @param shape Shape parameter k (strictly positive).
 * @param scale Scale parameter @f$ \lambda @f$ (strictly positive).
 * @return Density value f(x; k, @f$ \lambda @f$).
  * @note User-facing macro: call rweibull() instead (automatically injects `RNG_ARGS`).
 */
static inline real dweibull(real x, real shape, real scale) {
  if (shape <= (real)0.0f || scale <= (real)0.0f || x < (real)0.0f) return (real)0.0f;
  if (x == (real)0.0f) {
    if (shape < (real)1.0f) return (real)INFINITY;
    if (shape == (real)1.0f) return (real)1.0f / scale;
    return (real)0.0f;
  }
  real fraction = x / scale;
  return (shape / scale) * pow(fraction, shape - (real)1.0f) * exp(-pow(fraction, shape));
}

/**
 * @brief Cumulative distribution function (CDF) of the Weibull distribution.
 *
 * Computes F(q; k, @f$ \lambda @f$) = 1 - exp(-(q / @f$ \lambda @f$)^k) for non-negative q.
 *
 * @param q     Quantile threshold.
 * @param shape Shape parameter k (strictly positive).
 * @param scale Scale parameter @f$ \lambda @f$ (strictly positive).
 * @return Cumulative probability P(X <= q).
 */
static inline real pweibull(real q, real shape, real scale) {
  if (shape <= (real)0.0f || scale <= (real)0.0f) return (real)0.0f;
  if (q <= (real)0.0f) return (real)0.0f;
  return (real)1.0f - exp(-pow(q / scale, shape));
}

/**
 * @brief Quantile function (inverse CDF) of the Weibull distribution.
 *
 * Computes Q(p; k, @f$ \lambda @f$) = @f$ \lambda @f$ * (-log(1 - p))^{1 / k}.
 *
 * @param p     Probability level in.
 * @param shape Shape parameter k (strictly positive).
 * @param scale Scale parameter @f$ \lambda @f$ (strictly positive).
 * @return Quantile x such that P(X <= x) = p.
 */
static inline real qweibull(real p, real shape, real scale) {
  if (p < (real)0.0f || p > (real)1.0f || shape <= (real)0.0f || scale <= (real)0.0f) return (real)NAN;
  if (p == (real)0.0f) return (real)0.0f;
  if (p == (real)1.0f) return (real)INFINITY;
  return scale * pow(-log((real)1.0f - p), (real)1.0f / shape);
}

/**
 * @brief Generates a Weibull-distributed pseudo-random variate via inverse transform sampling.
 *
 * Uses @f$ \lambda @f$ * (-log(1 - U))^{1 / k} where U ~ U(0, 1) so that 1 - U lies in (0, 1].
 *
 * @param shape         Shape parameter k (strictly positive).
 * @param scale         Scale parameter @f$ \lambda @f$ (strictly positive).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from Weibull(k, @f$ \lambda @f$).
 * @par References:
 *   - Devroye, L. (1986). Non-Uniform Random Variate Generation. Springer-Verlag,
 *     Chapter 9, Section 1 (Inversion Method for Weibull Variates).
  * @note User-facing macro: call rweibull() instead (automatically injects `RNG_ARGS`).
 * @see rweibull()
 */
static inline real rweibull_internal(real shape, real scale, RNG_PROTOTYPE) {
  if (shape <= (real)0.0f || scale <= (real)0.0f) return (real)NAN;
  real u = rand_01(RNG_01_ARGS);
  // Since u is in [0,1), 1.0 - u is in (0,1], absolutely safe for the logarithm
  return scale * pow(-log((real)1.0f - u), (real)1.0f / shape);
}

// The macro hides the MT variables for the kernel call
/** @brief User-facing RNG macro for rweibull() (recommended). @details Wraps rweibull_internal() and automatically injects `RNG_ARGS`. @see rweibull_internal() */
#define rweibull(shape, scale) rweibull_internal((shape), (scale), RNG_ARGS)

// =========================================================================
// CHI-SQUARED DISTRIBUTION
// =========================================================================

/**
 * @brief Probability density function (PDF) of the Chi-Squared distribution.
 *
 * Parameterized via the Gamma equivalence: @f$ \chi^2 @f$(@f$ \nu @f$) \equiv Gamma(shape = @f$ \nu @f$/2, rate = 1/2).
 *
 * @param x  Quantile at which to evaluate the density (non-negative).
 * @param df Degrees of freedom @f$ \nu @f$ (positive integer).
 * @return Density value f(x; @f$ \nu @f$).
  * @note User-facing macro: call rchisq() instead (automatically injects `RNG_ARGS`).
 */
static inline real dchisq(real x, int df) {
  if (df <= 0) return (real)0.0f;
  // Chi-squared(df) is identical to Gamma(shape = df/2, rate = 0.5)
  return dgamma(x, df * (real)0.5f, (real)0.5f);
}

/**
 * @brief Cumulative distribution function (CDF) of the Chi-Squared distribution.
 *
 * Evaluated via `pgamma(q, df * 0.5, 0.5)`.
 *
 * @param q  Quantile threshold.
 * @param df Degrees of freedom @f$ \nu @f$ (positive integer).
 * @return Cumulative probability P(X <= q).
 */
static inline real pchisq(real q, int df) {
  if (df <= 0) return (real)0.0f;
  return pgamma(q, df * (real)0.5f, (real)0.5f);
}

/**
 * @brief Quantile function (inverse CDF) of the Chi-Squared distribution.
 *
 * Evaluated via `qgamma(p, df * 0.5, 0.5)`.
 *
 * @param p  Probability level in.
 * @param df Degrees of freedom @f$ \nu @f$ (positive integer).
 * @return Quantile x such that P(X <= x) = p.
 */
static inline real qchisq(real p, int df) {
  if (p < (real)0.0f || p > (real)1.0f || df <= 0) return (real)NAN;
  return qgamma(p, df * (real)0.5f, (real)0.5f);
}

/**
 * @brief Generates a Chi-Squared pseudo-random variate via Gamma sampling.
 *
 * Draws from Gamma(shape = @f$ \nu @f$/2, rate = 1/2) using `rgamma_internal`.
 *
 * @param df            Degrees of freedom @f$ \nu @f$ (positive integer).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from @f$ \chi^2 @f$(@f$ \nu @f$).
  * @note User-facing macro: call rchisq() instead (automatically injects `RNG_ARGS`).
 * @see rchisq()
 */
static inline real rchisq_internal(int df, RNG_PROTOTYPE) {
  if (df <= 0) return (real)NAN;
  return rgamma_internal(df * (real)0.5f, (real)0.5f, RNG_01_ARGS);
}

/** @brief User-facing RNG macro for rchisq() (recommended). @details Wraps rchisq_internal() and automatically injects `RNG_ARGS`. @see rchisq_internal() */
#define rchisq(df) rchisq_internal((df), RNG_ARGS)



// =========================================================================
// INVERSE GAMMA
// =========================================================================

/**
 * @brief Probability density function (PDF) of the Inverse-Gamma distribution.
 *
 * Evaluates f(x; @f$ \alpha @f$, @f$ \beta @f$) = @f$ \frac{\beta^\alpha}{\Gamma(\alpha)} @f$ x^{-@f$ \alpha @f$ - 1} e^{-@f$ \beta @f$ / x}
 * in log-space via `lgamma`.
 *
 * @param x     Quantile at which to evaluate the density (strictly positive).
 * @param shape Shape parameter @f$ \alpha @f$ (strictly positive).
 * @param rate  Rate/scale parameter @f$ \beta @f$ (strictly positive, where X = 1/Y, Y ~ Gamma(@f$ \alpha @f$, @f$ \beta @f$)).
 * @return Density value f(x; @f$ \alpha @f$, @f$ \beta @f$).
  * @note User-facing macro: call rinvgamma() instead (automatically injects `RNG_ARGS`).
 */

static inline real dinvgamma(const real x, const real shape, const real rate) {
  if (x <= (real)0.0f || shape <= (real)0.0f || rate <= (real)0.0f) return (real)0.0f;
  real log_pdf = shape * log(rate) - lgamma(shape) - (shape + (real)1.0f) * log(x) - (rate / x);
  return exp(log_pdf);
}

/**
 * @brief Cumulative distribution function (CDF) of the Inverse-Gamma distribution.
 *
 * Evaluated via the upper incomplete gamma identity:
 * F_{InvGamma}(x; @f$ \alpha @f$, @f$ \beta @f$) = 1 - F_{Gamma}(1/x; @f$ \alpha @f$, @f$ \beta @f$).
 *
 * @param x     Quantile threshold (strictly positive).
 * @param shape Shape parameter @f$ \alpha @f$ (strictly positive).
 * @param rate  Rate/scale parameter @f$ \beta @f$ (strictly positive).
 * @return Cumulative probability P(X <= x).
 */
static inline real pinvgamma(const real x, const real shape, const real rate) {
  if (x <= (real)0.0f || shape <= (real)0.0f || rate <= (real)0.0f) return (real)0.0f;
  return (real)1.0f - pgamma((real)1.0f / x, shape, rate);
}

/**
 * @brief Quantile function (inverse CDF) of the Inverse-Gamma distribution.
 *
 * Evaluated via Q_{InvGamma}(p; @f$ \alpha @f$, @f$ \beta @f$) = 1 / Q_{Gamma}(1 - p; @f$ \alpha @f$, @f$ \beta @f$).
 *
 * @param p     Probability level in.
 * @param shape Shape parameter @f$ \alpha @f$ (strictly positive).
 * @param rate  Rate/scale parameter @f$ \beta @f$ (strictly positive).
 * @return Quantile x such that P(X <= x) = p.
 */
static inline real qinvgamma(const real p, const real shape, const real rate) {
  if (shape <= (real)0.0f || rate <= (real)0.0f || p <= (real)0.0f) return (real)0.0f;
  if (p >= (real)1.0f) return INFINITY;
  real qg = qgamma((real)1.0f - p, shape, rate);
  if (qg <= (real)0.0f) return INFINITY;
  return (real)1.0f / qg;
}

/**
 * @brief Generates an Inverse-Gamma pseudo-random variate via reciprocal Gamma sampling.
 *
 * Draws G ~ Gamma(@f$ \alpha @f$, @f$ \beta @f$) and returns 1 / G, guarded against division by zero.
 *
 * @param shape         Shape parameter @f$ \alpha @f$ (strictly positive).
 * @param rate          Rate/scale parameter @f$ \beta @f$ (strictly positive).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from InvGamma(@f$ \alpha @f$, @f$ \beta @f$).
  * @note User-facing macro: call rinvgamma() instead (automatically injects `RNG_ARGS`).
 * @see rinvgamma()
 */
static inline real rinvgamma_internal(const real shape, const real rate, RNG_PROTOTYPE) {
  // Hier rgamma_internal direkt aufrufen und die MT-Zeiger bitscharf weiterreichen!
  real g = rgamma_internal(shape, rate, RNG_01_ARGS);
  if (g <= (real)0.0f) return (real)1e10f; // Schutzwall vor Division durch 0
  return (real)1.0f / g;
}
/** @brief User-facing RNG macro for rinvgamma() (recommended). @details Wraps rinvgamma_internal() and automatically injects `RNG_ARGS`. @see rinvgamma_internal() */
#define rinvgamma(shape, rate) rinvgamma_internal((shape), (rate), RNG_ARGS)

// ==============================================================================
// BETA DISTRIBUTION & STUDENT-T DISTRIBUTION (STABILIZED VIA CONTINUED FRACTIONS)
// ===============================================================================

/**
 * @brief Regularized incomplete beta function I_x(a, b) via modified Lentz's method.
 *
 * Evaluates the continued fraction representation of I_x(a, b) completely iteratively
 * (recursion-free for OpenCL C compatibility), using the symmetry relation
 * I_x(a, b) = 1 - I_{1-x}(b, a) when x exceeds (a + 1) / (a + b + 2) for rapid convergence.
 *
 * @param x Upper limit of integration in.
 * @param a First positive shape parameter (strictly positive).
 * @param b Second positive shape parameter (strictly positive).
 * @return Regularized incomplete beta value I_x(a, b) in.
 * @par References:
 *   - Lentz, W. J. (1976). "Generating Bessel functions in Mie scattering calculations
 *     using continued fractions". Applied Optics, 15(3), 668-671.
 *   - Press, W. H., Teukolsky, S. A., Vetterling, W. T., & Flannery, B. P. (2007).
 *     Numerical Recipes: The Art of Scientific Computing (3rd ed.), Section 6.4 ("betacf").
  * @note User-facing macro: call rbeta() instead (automatically injects `RNG_ARGS`).
 */
static inline real core_incomplete_beta(real x, real a, real b) {
  if (x <= (real)0.0f) return (real)0.0f;
  if (x >= (real)1.0f) return (real)1.0f;
  if (isnan(x) || isnan(a) || isnan(b)) return (real)NAN;
  
  int symmetric_flip = 0;
  real curr_x = x;
  real curr_a = a;
  real curr_b = b;
  
  if (x > (a + (real)1.0f) / (a + b + (real)2.0f)) {
    symmetric_flip = 1;
    curr_x = (real)1.0f - x;
    curr_a = b;
    curr_b = a;
  }
  
  real log_beta_const = lgamma(curr_a + curr_b) - (lgamma(curr_a) + lgamma(curr_b));
  real front = exp(log_beta_const + curr_a * log(curr_x) + curr_b * log((real)1.0f - curr_x));
  
  real safe_bound = (real)GPGPU_SAFE_MAX;
  if (safe_bound < (real)1e-7f) safe_bound = (real)1e-7f; 
  
  real qab = curr_a + curr_b;
  real qap = curr_a + (real)1.0f;
  real qam = curr_a - (real)1.0f;
  real c = (real)1.0f;
  
  real d = (real)1.0f - qab * curr_x / qap;
  if (fabs(d) < safe_bound) d = (d >= 0.0f) ? safe_bound : -safe_bound;
  d = (real)1.0f / d;
  real f = d;
  
  for (int m = 1; m <= 60; ++m) {
    real m_real = (real)m;
    real m2 = (real)2.0f * m_real;
    
    real aa = m_real * (curr_b - m_real) * curr_x / ((qam + m2) * (curr_a + m2));
    if (isnan(aa) || isinf(aa)) return (real)0.0f;
    
    d = (real)1.0f + aa * d;
    if (fabs(d) < safe_bound) d = (d >= 0.0f) ? safe_bound : -safe_bound;
    
    c = (real)1.0f + aa / (fabs(c) < safe_bound ? safe_bound : c);
    if (fabs(c) < safe_bound) c = (c >= 0.0f) ? safe_bound : -safe_bound;
    
    d = (real)1.0f / d;
    real delta = d * c;
    f *= delta;
    
    aa = -(curr_a + m_real) * (qab + m_real) * curr_x / ((curr_a + m2) * (qap + m2));
    if (isnan(aa) || isinf(aa)) return (real)0.0f;
    
    d = (real)1.0f + aa * d;
    if (fabs(d) < safe_bound) d = (d >= 0.0f) ? safe_bound : -safe_bound;
    
    c = (real)1.0f + aa / (fabs(c) < safe_bound ? safe_bound : c);
    if (fabs(c) < safe_bound) c = (c >= 0.0f) ? safe_bound : -safe_bound;
    
    d = (real)1.0f / d;
    delta = d * c;
    f *= delta;
    
    if (fabs(delta - (real)1.0f) < (real)GPGPU_EPSILON) {
      break;
    }
  }
  
  real result = front * f / curr_a;
  if (isnan(result) || isinf(result)) return (real)0.0f;
  
  if (symmetric_flip) return (real)1.0f - result;
  return result;
}


/**
 * @brief Probability density function (PDF) of the Beta distribution.
 *
 * Evaluates f(x; a, b) = @f$ \frac{x^{a-1}(1-x)^{b-1}}{B(a, b)} @f$ in log-space via `lgamma`.
 *
 * @param x      Quantile in.
 * @param shape1 First shape parameter a (strictly positive).
 * @param shape2 Second shape parameter b (strictly positive).
 * @return Density value f(x; a, b).
 */
static inline real dbeta(real x, real shape1, real shape2) {
  if (shape1 <= (real)0.0f || shape2 <= (real)0.0f || x < (real)0.0f || x > (real)1.0f) return (real)0.0f;
  if (x == (real)0.0f) return (shape1 < (real)1.0f) ? (real)INFINITY : ((shape1 == (real)1.0f) ? shape2 : (real)0.0f);
  if (x == (real)1.0f) return (shape2 < (real)1.0f) ? (real)INFINITY : ((shape2 == (real)1.0f) ? shape1 : (real)0.0f);
  
  real log_beta_const = lgamma(shape1 + shape2) - (lgamma(shape1) + lgamma(shape2));
  real log_density = log_beta_const + (shape1 - (real)1.0f) * log(x) + (shape2 - (real)1.0f) * log((real)1.0f - x);
  return exp(log_density);
}

/**
 * @brief Cumulative distribution function (CDF) of the Beta distribution.
 *
 * @param q      Quantile threshold.
 * @param shape1 First shape parameter a (strictly positive).
 * @param shape2 Second shape parameter b (strictly positive).
 * @return Cumulative probability I_q(a, b).
 */
static inline real pbeta(real q, real shape1, real shape2) {
  return core_incomplete_beta(q, shape1, shape2);
}

/**
 * @brief Quantile function (inverse CDF) of the Beta distribution.
 *
 * Uses a safeguarded Newton-Raphson / bisection hybrid solver (bracketed root-finding)
 * starting from the distribution mean a / (a + b) to guarantee convergence across both
 * FP32 and FP64 hardware.
 *
 * @param p      Probability level in.
 * @param shape1 First shape parameter a (strictly positive).
 * @param shape2 Second shape parameter b (strictly positive).
 * @return Quantile x in [0, 1] such that I_x(a, b) = p.
 * @par References:
 *   - Press, W. H., Teukolsky, S. A., Vetterling, W. T., & Flannery, B. P. (2007).
 *     Numerical Recipes (3rd ed.), Section 9.4 ("rtsafe" Safeguarded Newton-Raphson).
 */
static inline real qbeta(real p, real shape1, real shape2) {
  if (p < (real)0.0f || p > (real)1.0f || shape1 <= (real)0.0f || shape2 <= (real)0.0f) return (real)NAN;
  if (p == (real)0.0f) return (real)0.0f;
  if (p == (real)1.0f) return (real)1.0f;
  
  real a = shape1;
  real b = shape2;
  
  // 1. Stable starting value (Mean)
  real guess = a / (a + b);
  
  // 2. Strict limits for hedging (bisection bracket)
  real lower = 0.0f;
  real upper = 1.0f;
  
  for (int i = 0; i < 35; ++i) {
    real current_p = pbeta(guess, a, b);
    real error = current_p - p;
    
    // Convergence criterion has also to work on FP32 Single Precision
    if (fabs(error) < (real)1e-5f) break;
    
    // Narrow bounds based on the sign of the error
    if (error > 0.0f) {
      upper = guess;
    } else {
      lower = guess;
    }
    
    // Use our own, highly precise dbeta function straight away!
    // This prevents any scaling mismatch with pbeta.
    real deriv = dbeta(guess, a, b);
    
    // 3. Numerical filter against unstable Newton steps
    if (deriv < (real)1e-6f || !isfinite(deriv)) {
      // Derivation too flat -> Force safe bisection step
      guess = (lower + upper) * (real)0.5f;
    } else {
      real step = error / deriv;
      real next_guess = guess - step;
      
      // Check whether the Newton step breaks out of the current bracket
      if (next_guess <= lower || next_guess >= upper || !isfinite(next_guess)) {
        guess = (lower + upper) * (real)0.5f;
      } else {
        guess = next_guess;
      }
    }
    
    // Machine accuracy protection (FP32!) for the next run
    if (guess <= (real)0.0f) guess = (real)1e-6f;
    if (guess >= (real)1.0f) guess = (real)0.99995f;
  }
  
  return guess;
}


/**
 * @brief Generates a Beta-distributed pseudo-random variate via ratio of Gamma variates.
 *
 * Draws Y_1 ~ Gamma(a, 1) and Y_2 ~ Gamma(b, 1) and computes Y_1 / (Y_1 + Y_2).
 *
 * @param shape1        First shape parameter a > 0.
 * @param shape2        Second shape parameter b > 0.
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from Beta(a, b).
 * @par References:
 *   - Devroye, L. (1986). Non-Uniform Random Variate Generation. Springer-Verlag,
 *     Chapter 9, Section 4 (Johnk's / Gamma Ratio Theorem).
  * @note User-facing macro: call rbeta() instead (automatically injects `RNG_ARGS`).
 * @see rbeta()
 */
static inline real rbeta_internal(real shape1, real shape2, RNG_PROTOTYPE) {
  if (shape1 <= (real)0.0f || shape2 <= (real)0.0f) return (real)NAN;
  real y1 = rgamma_internal(shape1, (real)1.0f, RNG_01_ARGS);
  real y2 = rgamma_internal(shape2, (real)1.0f, RNG_01_ARGS);
  if (y1 + y2 == (real)0.0f) return (real)0.0f;
  return y1 / (y1 + y2);
}
/** @brief User-facing RNG macro for rbeta() (recommended). @details Wraps rbeta_internal() and automatically injects `RNG_ARGS`. @see rbeta_internal() */
#define rbeta(shape1, shape2) rbeta_internal((shape1), (shape2), RNG_ARGS)

// =========================================================================
// STUDENT-T DISTRIBUTION
// =========================================================================

/**
 * @brief Probability density function (PDF) of the Student's t-distribution.
 *
 * Evaluates f(x; @f$ \nu @f$) = @f$ \frac{\Gamma((\nu+1)/2)}{\sqrt{\nu\pi}\Gamma(\nu/2)} @f$} (1 + x^2/@f$ \nu @f$)^{-(@f$ \nu @f$+1)/2}
 * in log-space via `lgamma`.
 *
 * @param x  Quantile at which to evaluate the density.
 * @param df Degrees of freedom @f$ \nu @f$ > 0.
 * @return Density value f(x; @f$ \nu @f$).
  * @note User-facing macro: call rt() instead (automatically injects `RNG_ARGS`).
 */
static inline real dt(real x, int df) {
  if (df <= 0) return (real)0.0f;
  real log_numerator = lgamma(((real)df + (real)1.0f) * (real)0.5f);
  real log_denominator = (real)0.5f * log((real)df * (real)M_PI) + lgamma(df * (real)0.5f);
  real log_term = -(((real)df + (real)1.0f) * (real)0.5f) * log((real)1.0f + (x * x) / df);
  return exp(log_numerator - log_denominator + log_term);
}

/**
 * @brief Cumulative distribution function (CDF) of the Student's t-distribution.
 *
 * @param q  Quantile threshold.
 * @param df Degrees of freedom @f$ \nu @f$ > 0.
 * @return Cumulative probability P(T <= q).
 * @par References:
 *   - Abramowitz, M., & Stegun, I. A. (1964). Handbook of Mathematical Functions, Eq. 26.7.1.
 */
static inline real pt(real q, int df) {
  if (df <= 0) return (real)0.0f;
    real df_real = (real)df;
  
    real x = df_real / (df_real + q * q);

    real prob = (real)0.5f * pbeta(x, df_real * (real)0.5f, (real)0.5f);
  
  return (q > (real)0.0f) ? ((real)1.0f - prob) : prob;
}

/**
 * @brief Quantile function (inverse CDF) of the Student's t-distribution.
 *
 * Initializes with the first-order Cornish-Fisher / Peizer-Pratt asymptotic expansion
 * z + (z^3 + z) / (4@f$ \nu @f$), followed by up to 12 Newton-Raphson iterations.
 *
 * @param p  Probability level in.
 * @param df Degrees of freedom @f$ \nu @f$ > 0.
 * @return Quantile x such that P(T <= x) = p.
 * @par References:
 * 
 * Cornish, E. A., & Fisher, R. A. (1937). "Moments and Cumulants in the Specification
 * of Distributions". Revue de l'Institut International de Statistique, 5(4), 307-320.
*/
static inline real qt(real p, int df) {
  if (p < (real)0.0f || p > (real)1.0f || df <= 0) return (real)NAN;
  if (p == (real)0.0f) return (real)-INFINITY;
  if (p == (real)1.0f) return (real)INFINITY;
  if (p == (real)0.5f) return (real)0.0f;

  real df_real = (real)df;
  real z = qnorm(p, (real)0.0f, (real)1.0f);
  real guess = z + (z * z * z + z) / ((real)4.0f * df_real);
  
  for (int i = 0; i < 12; ++i) {
    real error = pt(guess, df) - p;
    if (fabs(error) < (real)1e-5f) break;
    real deriv = dt(guess, df);
    if (deriv == (real)0.0f) break;
    guess -= error / deriv;
  }
  return guess;
}

/**
 * @brief Generates a Student's t-distributed pseudo-random variate via normal-chi-squared ratio.
 * Computes Z / sqrt(V / @f$ \nu @f$) where Z ~ N(0, 1) (Box-Muller) and V ~ @f$ \chi^2 @f$(@f$ \nu @f$).
 * @param df            Degrees of freedom @f$ \nu @f$ > 0.
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from t(@f$ \nu @f$).
  * @note User-facing macro: call rt() instead (automatically injects `RNG_ARGS`).
 * @see rt()
 */
static inline real rt_internal(int df, RNG_PROTOTYPE) {
  if (df <= 0) return (real)NAN;
  
  real u1 = rand_01(RNG_01_ARGS);
  real u2 = rand_01(RNG_01_ARGS);
  real z = sqrt((real)-2.0f * log(u1)) * cos((real)2.0f * (real)M_PI * u2);
  
  real v = rchisq_internal(df, RNG_01_ARGS);
  
  return z / sqrt(v / (real)df);
}
/** @brief User-facing RNG macro for rt() (recommended). @details Wraps rt_internal() and automatically injects `RNG_ARGS`. @see rt_internal() */
#define rt(df) rt_internal((df), RNG_ARGS)


// =========================================================================
// F DISTRIBUTION
// =========================================================================

/**
 * @brief Probability density function (PDF) of the F-distribution.
 *
 * Evaluates the Fisher-Snedecor F density in log-space using `lgamma` to prevent
 * numerical overflow when degrees of freedom are large.
 *
 * @param x   Quantile at which to evaluate the density (x non-negative).
 * @param df1 Numerator degrees of freedom d_1 (positive integer).
 * @param df2 Denominator degrees of freedom d_2 (positive integer).
 * @return Density value f(x; d_1, d_2).
  * @note User-facing macro: call rf() instead (automatically injects `RNG_ARGS`).
 */
static inline real df(real x, int df1, int df2) {
  if (df1 <= 0 || df2 <= 0 || x < (real)0.0f) return (real)0.0f;
  if (x == (real)0.0f && df1 < 2) return (real)INFINITY;
  
  real log_numerator = ((real)df1 * (real)0.5f) * log((real)df1) + ((real)df2 * (real)0.5f) * log(df2) + lgamma((real)(df1 + df2) * (real)0.5f);
  real log_denominator = lgamma((real)df1 * (real)0.5f) + lgamma((real)df2 * (real)0.5f);
  real log_x_term = ((real)df1 * (real)0.5f - (real)1.0f) * log(x) - ((real)(df1 + df2) * (real)0.5f) * log((real)df1 * x + (real)df2);
  
  return exp(log_numerator - log_denominator + log_x_term);
}

/**
 * @brief Cumulative distribution function (CDF) of the F-distribution.
 *
 * Evaluated via the regularized incomplete beta identity:
 * P(F <= q) = I_{(d_1 q) / (d_1 q + d_2)}(d_1 / 2, d_2 / 2).
 *
 * @param q   Quantile threshold.
 * @param df1 Numerator degrees of freedom d_1 (positive integer).
 * @param df2 Denominator degrees of freedom d_2 (positive integer).
 * @return Cumulative probability P(F <= q).
 * @par References:
 *   - Abramowitz, M., & Stegun, I. A. (1964). Handbook of Mathematical Functions, Eq. 26.6.2.
 */
static inline real pf(real q, int df1, int df2) {
  if (df1 <= 0 || df2 <= 0) return (real)0.0f;
  if (q <= (real)0.0f) return (real)0.0f;
  real d1 = (real)df1;
  real d2 = (real)df2;
  real x = (d1 * q) / (d1 * q + d2);
  return pbeta(x, d1 * (real)0.5f, d2 * (real)0.5f);
}

/**
 * @brief Quantile function (inverse CDF) of the F-distribution.
 *
 * Inverts the incomplete beta relation x = I^{-1}_p(d_1/2, d_2/2) to obtain
 * an initial estimate (x * d_2) / (d_1 * (1 - x)), followed by up to 10
 * Newton-Raphson refinement steps.
 *
 * @param p   Probability level in.
 * @param df1 Numerator degrees of freedom d_1 (positive integer).
 * @param df2 Denominator degrees of freedom d_2 (positive integer).
 * @return Quantile q such that P(F <= q) = p.
 */
static inline real qf(real p, int df1, int df2) {
  if (p < (real)0.0f || p > (real)1.0f || df1 <= 0 || df2 <= 0) return (real)NAN;
  if (p == (real)0.0f) return (real)0.0f;
  if (p == (real)1.0f) return (real)INFINITY;
    
  real d1 = (real)df1;
  real d2 = (real)df2;
  
  real x = qbeta(p, d1 * (real)0.5f, d2 * (real)0.5f);
  real guess = (x * d2) / (d1 * ((real)1.0f - x));
  if (guess <= (real)0.0f) guess = (real)1e-5f;
  
  for (int i = 0; i < 10; ++i) {
    real error = pf(guess, df1, df2) - p;
    if (fabs(error) < (real)1e-6f) break;
    real deriv = df(guess, df1, df2);
    if (deriv == (real)0.0f) break;
    guess -= error / deriv;
    if (guess <= (real)0.0f) guess = (real)1e-5f;
  }
    return guess;
}

/**
 * @brief Generates an F-distributed pseudo-random variate via ratio of scaled Chi-Squared variates.
 *
 * Draws V_1 ~ @f$ \chi^2 @f$(d_1) and V_2 ~ @f$ \chi^2 @f$(d_2) and computes (V_1 / d_1) / (V_2 / d_2).
 *
 * @param df1           Numerator degrees of freedom d_1 (positive integer).
 * @param df2           Denominator degrees of freedom d_2 (positive integer).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from F(d_1, d_2).
  * @note User-facing macro: call rf() instead (automatically injects `RNG_ARGS`).
 * @see rf()
 */
static inline real rf_internal(int df1, int df2, RNG_PROTOTYPE) {
  if (df1 <= 0 || df2 <= 0) return (real)NAN;
  
  real v1 = rchisq_internal(df1, RNG_01_ARGS);
  real v2 = rchisq_internal(df2, RNG_01_ARGS);
  
  if (v2 == (real)0.0f) return (real)INFINITY;
  return (v1 / (real)df1) / (v2 / (real)df2);
}
/** @brief User-facing RNG macro for rf() (recommended). @details Wraps rf_internal() and automatically injects `RNG_ARGS`. @see rf_internal() */
#define rf(df1, df2) rf_internal((df1), (df2), RNG_ARGS)


// =========================================================================
// LOG-NORMAL DISTRIBUTION
// =========================================================================

/**
 * @brief Probability density function (PDF) of the Log-Normal distribution.
 *
 * Evaluated via `dnorm(log(x), meanlog, sdlog) / x` for positive x.
 *
 * @param x       Quantile at which to evaluate the density (positive).
 * @param meanlog Mean of the distribution on the log scale (@f$ \mu @f$).
 * @param sdlog   Standard deviation on the log scale (@f$ \sigma @f$, positive).
 * @return Density value f(x; @f$ \mu @f$, @f$ \sigma @f$).
  * @note User-facing macro: call rlnorm() instead (automatically injects `RNG_ARGS`).
 */
static inline real dlnorm(real x, real meanlog, real sdlog) {
  if (sdlog <= (real)0.0f || x <= (real)0.0f) return (real)0.0f;
  return dnorm(log(x), meanlog, sdlog) / x;
}

/**
 * @brief Cumulative distribution function (CDF) of the Log-Normal distribution.
 *
 * Evaluated via `pnorm(log(q), meanlog, sdlog)` for positive q.
 *
 * @param q       Quantile threshold.
 * @param meanlog Mean on the log scale (@f$ \mu @f$).
 * @param sdlog   Standard deviation on the log scale (@f$ \sigma @f$, positive).
 * @return Cumulative probability P(X <= q).
 */
static inline real plnorm(real q, real meanlog, real sdlog) {
  if (sdlog <= (real)0.0f) return (real)0.0f;
  if (q <= (real)0.0f) return (real)0.0f;
  // pnorm(log(q), meanlog, sdlog)
  return pnorm(log(q), meanlog, sdlog);
}

/**
 * @brief Quantile function (inverse CDF) of the Log-Normal distribution.
 *
 * Evaluated via `exp(qnorm(p, meanlog, sdlog))`.
 *
 * @param p       Probability level in.
 * @param meanlog Mean on the log scale (@f$ \mu @f$).
 * @param sdlog   Standard deviation on the log scale (@f$ \sigma @f$, positive).
 * @return Quantile x such that P(X <= x) = p.
 */
static inline real qlnorm(real p, real meanlog, real sdlog) {
  if (p < (real)0.0f || p > (real)1.0f || sdlog <= (real)0.0f) return (real)NAN;
  if (p == (real)0.0f) return (real)0.0f;
  if (p == (real)1.0f) return (real)INFINITY;
  // exp(qnorm(p, meanlog, sdlog))
  return exp(qnorm(p, meanlog, sdlog));
}

/**
 * @brief Generates a Log-Normal pseudo-random variate via exponentiated Normal draw.
 *
 * Generates Z ~ N(0, 1) using Box-Muller and returns exp(@f$ \mu @f$ + @f$ \sigma @f$ Z).
 *
 * @param meanlog       Mean on the log scale (@f$ \mu @f$).
 * @param sdlog         Standard deviation on the log scale (@f$ \sigma @f$, positive).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from LogNormal(@f$ \mu @f$, @f$ \sigma @f$^2).
  * @note User-facing macro: call rlnorm() instead (automatically injects `RNG_ARGS`).
 * @see rlnorm()
 */
static inline real rlnorm_internal(real meanlog, real sdlog, RNG_PROTOTYPE) {
  if (sdlog <= (real)0.0f) return (real)NAN;
  
  // Generate standard normally distributed pair (Box-Muller)
  real u1 = rand_01(RNG_01_ARGS);
  real u2 = rand_01(RNG_01_ARGS);
  real z = sqrt((real)-2.0f * log(u1)) * cos((real)2.0f * (real)M_PI * u2);
  
  // Transformieren zu log-normal
  real y = meanlog + sdlog * z;
  return exp(y);
}

/** @brief User-facing RNG macro for rlnorm() (recommended). @details Wraps rlnorm_internal() and automatically injects `RNG_ARGS`. @see rlnorm_internal() */
#define rlnorm(meanlog, sdlog) rlnorm_internal((meanlog), (sdlog), RNG_ARGS)

// =========================================================================
// CAUCHY DISTRIBUTION
// =========================================================================

/**
 * @brief Probability density function (PDF) of the Cauchy distribution.
 *
 * Evaluates f(x; x_0, @f$ \gamma @f$) = @f$ \frac{1}{\pi \gamma [1 + ((x - x_0)/\gamma)^2]} @f$.
 *
 * @param x        Quantile at which to evaluate the density.
 * @param location Location parameter x_0.
 * @param scale    Scale parameter @f$ \gamma @f$ (strictly positive).
 * @return Density value f(x; x_0, @f$ \gamma @f$).
  * @note User-facing macro: call rcauchy() instead (automatically injects `RNG_ARGS`).
 */
static inline real dcauchy(real x, real location, real scale) {
  if (scale <= (real)0.0f) return (real)0.0f;
  real x_scaled = (x - location) / scale;
  return (real)(1.0f / M_PI) * (scale / (scale * scale + (x - location) * (x - location)));
}

/**
 * @brief Cumulative distribution function (CDF) of the Cauchy distribution.
 *
 * Evaluates F(q; x_0, @f$ \gamma @f$) = 0.5 + (1 / @f$ \pi @f$) * atan((q - x_0) / @f$ \gamma @f$).
 *
 * @param q        Quantile threshold.
 * @param location Location parameter x_0.
 * @param scale    Scale parameter @f$ \gamma @f$ (strictly positive).
 * @return Cumulative probability P(X <= q).
 */
static inline real pcauchy(real q, real location, real scale) {
  if (scale <= (real)0.0f) return (real)0.0f;
  return (real)0.5f + (real)(1.0f / M_PI) * atan((q - location) / scale);
}

/**
 * @brief Quantile function (inverse CDF) of the Cauchy distribution.
 *
 * Evaluates Q(p; x_0, @f$ \gamma @f$) = x_0 + @f$ \gamma @f$ * tan(@f$ \pi @f$ * (p - 0.5)).
 *
 * @param p        Probability level in.
 * @param location Location parameter x_0.
 * @param scale    Scale parameter @f$ \gamma @f$ (strictly positive).
 * @return Quantile x such that P(X <= x) = p.
 */
static inline real qcauchy(real p, real location, real scale) {
  if (p < (real)0.0f || p > (real)1.0f || scale <= (real)0.0f) return (real)NAN;
  if (p == (real)0.0f) return (real)-INFINITY;
  if (p == (real)1.0f) return (real)INFINITY;
  return location + scale * tan((real)M_PI * (p - (real)0.5f));
}

/**
 * @brief Generates a Cauchy-distributed pseudo-random variate via inverse transform sampling.
 *
 * Evaluates x_0 + @f$ \gamma @f$ * tan(@f$ \pi @f$ * (U - 0.5)) where U ~ U(0, 1).
 *
 * @param location      Location parameter x_0.
 * @param scale         Scale parameter @f$ \gamma @f$ (strictly positive).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from Cauchy(x_0, @f$ \gamma @f$).
 * @par References:
 *   - Devroye, L. (1986). Non-Uniform Random Variate Generation. Springer-Verlag,
 *     Chapter 9, Section 2 (Inversion Method for Cauchy Variates).
  * @note User-facing macro: call rcauchy() instead (automatically injects `RNG_ARGS`).
 * @see rcauchy()
 */
static inline real rcauchy_internal(real location, real scale, RNG_PROTOTYPE) {
  if (scale <= (real)0.0f) return (real)NAN;
  real u = rand_01(RNG_01_ARGS);
  // Since rand_01 lies in the interval [0, 1), this is mathematically absolutely stable
  return location + scale * tan((real)M_PI * (u - (real)0.5f));
}

/** @brief User-facing RNG macro for rcauchy() (recommended). @details Wraps rcauchy_internal() and automatically injects `RNG_ARGS`. @see rcauchy_internal() */
#define rcauchy(location, scale) rcauchy_internal((location), (scale), RNG_ARGS)

// =========================================================================
// LOGISTIC DISTRIBUTION
// =========================================================================

/**
 * @brief Probability density function (PDF) of the Logistic distribution.
 *
 * Evaluates f(x; @f$ \mu @f$, s) = @f$ \frac{e^{-(x-\mu)/s}}{s (1 + e^{-(x-\mu)/s})^2} @f$,
 * guarded against floating-point overflow for |z| above 50.
 *
 * @param x        Quantile at which to evaluate the density.
 * @param location Location parameter @f$ \mu @f$.
 * @param scale    Scale parameter s (strictly positive).
 * @return Density value f(x; @f$ \mu @f$, s).
  * @note User-facing macro: call rlogis() instead (automatically injects `RNG_ARGS`).
 */
static inline real dlogis(real x, real location, real scale) {
  if (scale <= (real)0.0f) return (real)0.0f;
  real z = (x - location) / scale;
  // Avoiding numerical overflows with extreme z values
  if (z > (real)50.0f || z < (real)-50.0f) return (real)0.0f;
  real e = exp(-z);
  return e / (scale * ((real)1.0f + e) * ((real)1.0f + e));
}

/**
 * @brief Cumulative distribution function (CDF) of the Logistic distribution.
 *
 * Evaluates F(q; @f$ \mu @f$, s) = @f$ \frac{1}{1 + e^{-(q-\mu)/s}} @f$.
 *
 * @param q        Quantile threshold.
 * @param location Location parameter @f$ \mu @f$.
 * @param scale    Scale parameter s (strictly positive).
 * @return Cumulative probability P(X <= q).
 */
static inline real plogis(real q, real location, real scale) {
  if (scale <= (real)0.0f) return (real)0.0f;
  real z = (q - location) / scale;
  return (real)1.0f / ((real)1.0f + exp(-z));
}

/**
 * @brief Quantile function (inverse CDF) of the Logistic distribution.
 *
 * Evaluates the logit transform Q(p; @f$ \mu @f$, s) = @f$ \mu @f$ + s * log(p / (1 - p)).
 *
 * @param p        Probability level in.
 * @param location Location parameter @f$ \mu @f$.
 * @param scale    Scale parameter s (strictly positive).
 * @return Quantile x such that P(X <= x) = p.
 */
static inline real qlogis(real p, real location, real scale) {
  if (p < (real)0.0f || p > (real)1.0f || scale <= (real)0.0f) return (real)NAN;
  if (p == (real)0.0f) return (real)-INFINITY;
  if (p == (real)1.0f) return (real)INFINITY;
  return location + scale * log(p / ((real)1.0f - p));
}

/**
 * @brief Generates a Logistically distributed pseudo-random variate via inverse transform.
 *
 * Evaluates @f$ \mu @f$ + s * log(U / (1 - U)) where U ~ U(0, 1), clamped away from 0 to prevent -Inf.
 *
 * @param location      Location parameter @f$ \mu @f$.
 * @param scale         Scale parameter s (strictly positive).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Pseudo-random draw from Logistic(@f$ \mu @f$, s).
 * @par References:
 *   - Devroye, L. (1986). Non-Uniform Random Variate Generation. Springer-Verlag,
 *     Chapter 9, Section 2 (Inversion Method for Logistic Variates).
  * @note User-facing macro: call rlogis() instead (automatically injects `RNG_ARGS`).
 * @see rlogis()
 */
static inline real rlogis_internal(real location, real scale, RNG_PROTOTYPE) {
  if (scale <= (real)0.0f) return (real)NAN;
  real u = rand_01(RNG_01_ARGS);
  // Since u is in [0, 1), 1-u > 0, log() is safely protected from -Inf errors
  if (u == (real)0.0f) u = (real)1e-7f; 
  return location + scale * log(u / ((real)1.0f - u));
}

// The macro hides the MT variables for the kernel call
/** @brief User-facing RNG macro for rlogis() (recommended). @details Wraps rlogis_internal() and automatically injects `RNG_ARGS`. @see rlogis_internal() */
#define rlogis(location, scale) rlogis_internal((location), (scale), RNG_ARGS)

// =========================================================================
// LIN-ALG WORKSPACE FOR MODEL FITTING (WITHOUT MALLOC / ZERO-ALLOCATION)
// =========================================================================

/**
 * @brief Solves the linear least-squares problem min ||A * x - b||_2 via Householder QR decomposition.
 *
 * Operates entirely in caller-provided workspace arrays without dynamic memory allocation
 * (`malloc` is unsupported in OpenCL C). Applies sequential Householder reflections to transform
 * A into an upper triangular matrix R and simultaneously updates Q^T b, followed by back-substitution.
 *
 * @param A_in Pointer to the m x n design matrix (row-major layout).
 * @param b_in Pointer to the m-dimensional right-hand side response vector.
 * @param m    Number of observations / equations (must satisfy m >= n).
 * @param n    Number of parameters / unknowns.
 * @param x    Output buffer (length n) receiving the estimated least-squares coefficients.
 * @param R    Workspace buffer (length m * n) overwritten with the upper triangular factor R.
 * @param qty  Workspace buffer (length m) overwritten with Q^T b.
 * @return 0 on success, or -1 on invalid dimensions, null pointers, or rank deficiency.
 * @par References:
 *   - Golub, G. H., & Van Loan, C. F. (2013). Matrix Computations (4th ed.). Johns Hopkins
 *     University Press, Section 5.2.1 (Householder QR Factorization) & Section 5.3.3.
 */
static inline int core_qr_ls_solve(const real *A_in, const real *b_in, int m, int n, real *x, real *R, real *qty) {
    if (m < n || !A_in || !b_in || !x || !R || !qty) return -1;

    for (int i = 0; i < m * n; i++) R[i] = A_in[i];
    for (int i = 0; i < m; i++) qty[i] = b_in[i];

    for (int k = 0; k < n; k++) {
        real nrm2 = (real)0.0;
        for (int i = k; i < m; i++) nrm2 += R[i * n + k] * R[i * n + k];
        real norm = sqrt(nrm2);
        
        if (norm < (real)GPGPU_EPSILON) return -1;

        real ak = R[k * n + k];
        real alpha = (ak > (real)0.0) ? -norm : norm;
        real u1 = ak - alpha;
        
        if (fabs(u1) < (real)GPGPU_EPSILON) continue; 

        R[k * n + k] = alpha;

        real denom = alpha * u1;
        if (fabs(denom) < (real)GPGPU_EPSILON) denom = (denom < (real)0) ? -(real)GPGPU_EPSILON : (real)GPGPU_EPSILON;

        for (int j = k + 1; j < n; j++) {
            real dot = R[k * n + j];
            for (int i = k + 1; i < m; i++) {
                dot += (R[i * n + k] / u1) * R[i * n + j];
            }
            real beta = dot / denom;
            
            R[k * n + j] -= beta * u1;
            for (int i = k + 1; i < m; i++) R[i * n + j] -= beta * R[i * n + k];
        }

        real dot_b = qty[k];
        for (int i = k + 1; i < m; i++) {
            dot_b += (R[i * n + k] / u1) * qty[i];
        }
        real beta_b = dot_b / denom;
        
        qty[k] -= beta_b * u1;
        for (int i = k + 1; i < m; i++) qty[i] -= beta_b * R[i * n + k];
    }

    for (int i = n - 1; i >= 0; i--) {
        real sum = qty[i];
        for (int j = i + 1; j < n; j++) sum -= R[i * n + j] * x[j];
        if (fabs(R[i * n + i]) < (real)GPGPU_EPSILON) return -1;
        x[i] = sum / R[i * n + i];
    }
    return 0;
}

/**
 * @brief Constructs a normalized Vandermonde polynomial design matrix over.
 *
 * Maps predictor values x_i onto x_norm = (x_i - min(x)) / (max(x) - min(x)) to prevent
 * ill-conditioning of high-degree Vandermonde matrices in single-precision (FP32) arithmetic.
 *
 * @param x_data      Pointer to the m-element predictor array.
 * @param m           Number of observations (m > 0).
 * @param degree      Polynomial degree d (degree >= 0; creates n = d + 1 columns).
 * @param A_out       Output buffer (length m * (degree + 1), row-major) for the design matrix.
 * @param x_min_out   Output scalar receiving min(x_data) for later coefficient back-transformation.
 * @param x_scale_out Output scalar receiving max(x_data) - min(x_data).
 * @return 0 on success, or -1 on invalid arguments.
 * @par References:
 *   - Higham, N. J. (2002). Accuracy and Stability of Numerical Algorithms (2nd ed.). SIAM,
 *     Chapter 22 (Vandermonde Systems and Conditioning via Domain Shifting/Scaling).
 */
static inline int generate_poly_design_matrix_safe(const real *x_data, int m, int degree, real *A_out, real *x_min_out, real *x_scale_out) {
    if (!x_data || !A_out || m <= 0 || degree < 0 || !x_min_out || !x_scale_out) return -1;
    int n = degree + 1;

    real min_x = x_data[0];
    real max_x = x_data[0];
    for (int i = 1; i < m; i++) {
        if (x_data[i] < min_x) min_x = x_data[i];
        if (x_data[i] > max_x) max_x = x_data[i];
    }

    real range = max_x - min_x;
    if (fabs(range) < (real)GPGPU_EPSILON) range = (real)GPGPU_EPSILON; 

    *x_min_out = min_x;
    *x_scale_out = range;

    for (int i = 0; i < m; i++) {
        real x_norm = (x_data[i] - min_x) / range;
        A_out[i * n + 0] = (real)1.0;
        for (int j = 1; j < n; j++) {
            real val = A_out[i * n + (j - 1)] * x_norm;
            if (fabs(val) < (real)GPGPU_EPSILON) val = (real)0.0; 
            A_out[i * n + j] = val;
        }
    }
    return 0;
}

/**
 * @brief Transforms normalized polynomial coefficients back to the original unscaled x-domain.
 *
 * Expands @f$\sum_{j=0}^{d} c_j ((x - x_{min}) / x_{scale})^j@f$ using Pascal's triangle binomial
 * coefficients to recover @f$\sum_{k=0}^{d} a_k x^k@f$ without dynamic memory allocation.
 *
 * @param c_norm      Pointer to the (degree + 1) coefficients fitted on the normalized domain.
 * @param degree      Polynomial degree d (degree >= 0).
 * @param x_min       Minimum predictor value used during normalization.
 * @param x_scale     Predictor range (max - min) used during normalization.
 * @param a_orig      Output buffer (length degree + 1) receiving coefficients on the original scale.
 * @param binom_space Scratch buffer (length (degree + 1)^2) for Pascal's triangle coefficients.
 * @return 0 on success, or -1 on invalid arguments or near-zero scale.
 */
static inline int restore_original_coefficients(const real *c_norm, int degree, real x_min, real x_scale, real *a_orig, real *binom_space) {
    if (!c_norm || !a_orig || degree < 0 || !binom_space) return -1;
    if (fabs(x_scale) < (real)GPGPU_EPSILON) return -1;

    int n = degree + 1;
    for (int i = 0; i < n; i++) a_orig[i] = (real)0.0;
    for (int i = 0; i < n * n; i++) binom_space[i] = (real)0.0;

    for (int i = 0; i < n; i++) {
        binom_space[i * n + 0] = (real)1.0;
        for (int j = 1; j <= i; j++) {
            binom_space[i * n + j] = binom_space[(i - 1) * n + (j - 1)] + binom_space[(i - 1) * n + j];
        }
    }

    for (int j = 0; j < n; j++) {
        real c_val = c_norm[j];
        if (fabs(c_val) < (real)GPGPU_EPSILON) continue; 
        real inv_scale_pow = (real)1.0 / pow(x_scale, (real)j);
        
        for (int k = 0; k <= j; k++) {
            real b_coeff = binom_space[j * n + k];
            real min_pow = pow(-x_min, (real)(j - k));
            real term = c_val * inv_scale_pow * b_coeff * min_pow;
            if (fabs(term) < (real)GPGPU_EPSILON) term = (real)0.0;
            a_orig[k] += term;
        }
    }
    return 0;
}

/**
 * @brief Computes the lower-triangular Cholesky decomposition @f$ \Sigma = L * L^T @f$.
 *
 * Uses the Cholesky-Banachiewicz row-by-row algorithm on a symmetric positive-definite
 * m x m matrix. Zeroes the upper triangle of L explicitly.
 *
 * @param Sigma Pointer to the m x m symmetric positive-definite matrix (row-major).
 * @param m     Matrix dimension (m > 0).
 * @param L     Output buffer (length m * m, row-major) receiving the lower-triangular factor L.
 * @return 0 on success, or -1 if Sigma is non-positive-definite or arguments are invalid.
 * @par References:
 *   - Golub, G. H., & Van Loan, C. F. (2013). Matrix Computations (4th ed.), Section 4.2.3.
 */
static inline int core_cholesky(const real *Sigma, int m, real *L) {
    for (int i = 0; i < m * m; i++) L[i] = (real)0.0;
    for (int i = 0; i < m; i++) {
        for (int j = 0; j <= i; j++) {
            real sum = Sigma[i * m + j];
            for (int k = 0; k < j; k++) sum -= L[i * m + k] * L[j * m + k];
            if (i == j) {
                if (sum <= (real)GPGPU_EPSILON) return -1;
                L[i * m + j] = sqrt(sum);
            } else {
                real l_diag = L[j * m + j];
                if (fabs(l_diag) < (real)GPGPU_EPSILON) l_diag = (l_diag < (real)0) ? -(real)GPGPU_EPSILON : (real)GPGPU_EPSILON;
                L[i * m + j] = sum / l_diag;
            }
        }
    }
    return 0;
}

/**
 * @brief Solves a lower-triangular linear system L * y = b via forward substitution.
 *
 * @param L Pointer to the m x m lower-triangular matrix (row-major).
 * @param b Pointer to the m-dimensional right-hand side vector.
 * @param m System dimension (m > 0).
 * @param y Output buffer (length m) receiving the solution vector y.
 * @return 0 on success, or -1 if a diagonal element is near zero or arguments are invalid.
 */
static inline void core_forward_substitute(const real *L, int m, const real *input, real *output) {
    for (int i = 0; i < m; i++) {
        real sum = input[i];
        for (int j = 0; j < i; j++) sum -= L[i * m + j] * output[j];
        real l_diag = L[i * m + i];
        if (fabs(l_diag) < (real)GPGPU_EPSILON) l_diag = (l_diag < (real)0) ? -(real)GPGPU_EPSILON : (real)GPGPU_EPSILON;
        output[i] = sum / l_diag;
    }
}

/**
 * @brief Fits Ordinary (OLS), Weighted (WLS), or Generalized Least Squares (GLS) models.
 *
 * Whitens the design matrix A and response vector b using either the Cholesky factor L of
 * the error covariance matrix @f$ \Sigma @f$ (solving $f@L * \tilde{A} = A and L * \tilde{b}  = b @f$ via
 * forward substitution) or diagonal observation weights w_i, then invokes `core_qr_ls_solve`.
 * Operates completely without dynamic memory allocation using caller-supplied workspaces.
 *
 * @param A_in              Pointer to the m x n design matrix (row-major).
 * @param b_in              Pointer to the m-element response vector.
 * @param m                 Number of observations (m >= n).
 * @param n                 Number of regression parameters.
 * @param Sigma             Optional m x m covariance matrix for GLS (pass NULL if unused).
 * @param weights           Optional m-element observation weight vector for WLS (pass NULL for OLS).
 * @param x_out             Output buffer (length n) receiving the fitted parameter vector.
 * @param workspace_A_tilde Workspace buffer (length m * n) for whitened design matrix.
 * @param workspace_b_tilde Workspace buffer (length m) for whitened response vector.
 * @param workspace_L       Workspace buffer (length m * m) for Cholesky factor (only needed if Sigma != NULL).
 * @param workspace_col     Workspace buffer (length m) for column extraction (only needed if Sigma != NULL).
 * @param workspace_R       Workspace buffer (length m * n) for QR upper triangular matrix R.
 * @param workspace_qty     Workspace buffer (length m) for QR rotated response Q^T @f$ \tilde{b} @f$.
 * @return 0 on success, or -1 on invalid inputs, non-positive-definite Sigma, or rank deficiency.
 * @par References:
 *   - Aitken, A. C. (1936). "On Least Squares and Linear Combination of Observations".
 *     Proceedings of the Royal Society of Edinburgh, 55, 42-48.
 *   - Golub, G. H., & Van Loan, C. F. (2013). Matrix Computations (4th ed.), Section 6.1.
 */
static inline int wls_gls_fit(const real *A_in, const real *b_in, int m, int n, 
                              const real *Sigma, const real *weights, real *x_out,
                              real *workspace_A_tilde, real *workspace_b_tilde,
                              real *workspace_L, real *workspace_col,
                              real *workspace_R, real *workspace_qty) {
    if (m < n || !A_in || !b_in || !x_out || !workspace_A_tilde || !workspace_b_tilde || !workspace_R || !workspace_qty) return -1;

    if (Sigma != 0) {
        if (!workspace_L || !workspace_col) return -1;
        if (core_cholesky(Sigma, m, workspace_L) != 0) return -1;
        core_forward_substitute(workspace_L, m, b_in, workspace_b_tilde);
        for (int j = 0; j < n; j++) {
            for (int i = 0; i < m; i++) workspace_col[i] = A_in[i * n + j];
            core_forward_substitute(workspace_L, m, workspace_col, workspace_R);
            for (int i = 0; i < m; i++) workspace_A_tilde[i * n + j] = workspace_R[i];
        }
    } else if (weights != 0) { 
        for (int i = 0; i < m; i++) {
            real w_sqrt = sqrt(weights[i]);
            workspace_b_tilde[i] = b_in[i] * w_sqrt;
            for (int j = 0; j < n; j++) workspace_A_tilde[i * n + j] = A_in[i * n + j] * w_sqrt;
        }
    } else {
        for (int i = 0; i < m * n; i++) workspace_A_tilde[i] = A_in[i];
        for (int i = 0; i < m; i++) workspace_b_tilde[i] = b_in[i];
    }
    return core_qr_ls_solve(workspace_A_tilde, workspace_b_tilde, m, n, x_out, workspace_R, workspace_qty);
}

/**
 * @brief High-level zero-allocation polynomial least-squares regression solver.
 *
 * Partitions a single contiguous `total_workspace` buffer into sub-workspaces, constructs
 * a domain-normalized Vandermonde design matrix, solves the least-squares problem via
 * Householder QR, and transforms coefficients back to the original unscaled x-domain.
 *
 * @param x_data          Pointer to the m-element predictor vector.
 * @param y_data          Pointer to the m-element response vector.
 * @param m               Number of data points (must satisfy m >= degree + 1).
 * @param degree          Polynomial degree d (degree >= 0).
 * @param a_out           Output buffer (length degree + 1) receiving polynomial coefficients [a_0, ..., a_d].
 * @param total_workspace Contiguous scratch buffer of size at least:
 *                        `2 * m * (degree + 1) + m + (degree + 1) + (degree + 1)^2` elements.
 * @return 0 on success, or -1 on invalid dimensions, rank deficiency, or scaling failure.
 */
static inline int ls_poly_fit(const real *x_data, const real *y_data, int m, int degree, real *a_out, real *total_workspace) {
    if (!x_data || !y_data || !a_out || degree < 0 || m < (degree + 1) || !total_workspace) return -1;
    int n = degree + 1;

    real *A_design    = total_workspace;
    real *c_norm      = A_design + (m * n);
    real *A_tilde     = c_norm + n;
    real *b_tilde     = A_tilde + (m * n);
    real *binom_space = b_tilde + m; 
    
    real *workspace_R   = A_tilde; 
    real *workspace_qty = b_tilde;

    real x_min = (real)0.0;
    real x_scale = (real)1.0;

    if (generate_poly_design_matrix_safe(x_data, m, degree, A_design, &x_min, &x_scale) != 0) return -1;
    if (wls_gls_fit(A_design, y_data, m, n, 0, 0, c_norm, A_tilde, b_tilde, 0, 0, workspace_R, workspace_qty) != 0) return -1;
    if (restore_original_coefficients(c_norm, degree, x_min, x_scale, a_out, binom_space) != 0) return -1;

    return 0; 
}

// --- Compact Cholesky function & Multivariate Normal Distribution ---

// =========================================================================
// COMPACT CHOLESKY (ADDRESS-SPACE OVERLOADED, ZERO-ALLOCATION)
// =========================================================================

// =========================================================================
// MATRIX LAYOUT WITH DIRTY-FLAG (memory size: dim * dim + 1) USED in MVN
// FUNCTIONS BELOW:
// Layout of A (size dim * dim + 1):
//   [0 .. dim*dim - 1] :
//     Upper triangle + diagonal = sigma,
//     strictly lower triangle = L
//   [dim*dim] : status flag (1.0 = L is current, <= 0.0 = dirty / recalculate)
// =========================================================================

 
// Auxiliary macro: Mark as dirty if sigma has been changed
#define MARK_SIGMA_DIRTY(A, dim) ((A)[(dim) * (dim)] = (real)-1.0f)

/**
 * @brief In-place lower-triangular Cholesky decomposition (`__private` address space).
 *
 * Overwrites the lower triangle of the symmetric positive-definite `dim x dim` matrix `A`
 * with its Cholesky factor L such that @f$ A = L * L^T @f$, while preserving the upper triangle.
 * dense implementation of core_cholesky.
 *
 * Recalculates L in the lower triangle only if the flag at A[dim*dim] <= 0.
 * Sets flag to 1.0 on success.
 *
 * Define implementation once as a generic macro. This is due to the
 * necessity to call this OpenCL function with __global (via the
 * kernel) and in other places with __private (within larger OpenCL
 * functions) arguments!
 *
 * @param A   Pointer to a thread-private `dim x dim` matrix (row-major).
 * @param dim Dimension of the matrix (dim > 0).
 * @return 0 on success, or -1 if A is not positive-definite or arguments are invalid.
 * @par References:
 *   - Golub, G. H., & Van Loan, C. F. (2013). Matrix Computations (4th ed.), Section 4.2.3.
 */
#define DEFINE_CORE_CHOLESKY_COMPACT(ADDR_SPACE) \
__attribute__((overloadable)) \
static inline int core_cholesky_compact(ADDR_SPACE real *A, int dim) { \
    if (A[dim * dim] > (real)0.0f) return 0; \
    for (int i = 0; i < dim; i++) { \
        for (int j = 0; j < i; j++) { \
            real sum = A[j * dim + i]; \
            for (int k = 0; k < j; k++) sum -= A[i * dim + k] * A[j * dim + k]; \
            real diag_sq = A[j * dim + j]; \
            for (int k = 0; k < j; k++) { \
                real l_jk = A[j * dim + k]; \
                diag_sq -= l_jk * l_jk; \
            } \
            if (diag_sq <= (real)GPGPU_EPSILON) return -1; \
            A[i * dim + j] = sum / sqrt(diag_sq); \
        } \
        real diag_sq_i = A[i * dim + i]; \
        for (int k = 0; k < i; k++) { \
            real l_ik = A[i * dim + k]; \
            diag_sq_i -= l_ik * l_ik; \
        } \
        if (diag_sq_i <= (real)GPGPU_EPSILON) return -1; \
    } \
    A[dim * dim] = (real)1.0f; \
    return 0; \
}

// Now create both variants with a one-liner (also __local if necessary)
DEFINE_CORE_CHOLESKY_COMPACT(__private)
DEFINE_CORE_CHOLESKY_COMPACT(__global)

// ============================================================================
// MULTIVARIATE NORMAL DISTRIBUTION (ADDRESS-SPACE OVERLOADED, ZERO-ALLOCATION)
// ============================================================================
  
/**
 * @brief Generates a multivariate normal random vector (all buffers in `__private` memory).
 *
 * Computes @f$ X = \mu + L * Z @f$ where @f$ \Sigma = L * L^T @f$ and @f$ Z \sim N(0, I_d) @f$
 * is generated on the fly using Box-Muller pairs without storing Z in
 * a temporary vector.
 *
 * Automatically creates cholesky factor of Sigma if necessary, that's
 * why it's called Sigma_L and is one element larger than dim^2 wich
 * serves as dirty flag
 *
 * @param mu            Mean vector of length `dim` (`__private`).
 * @param Sigma_L       Covariance matrix `dim x dim` (`__private`); lower triangle is overwritten
 *                      with Cholesky factor L on first call (pass `is_cholesky = 1` thereafter).
 * @param dim           Vector dimension (dim > 0).
 * @param out_vector    Output buffer of length `dim` (`__private`).
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return 0 on success, or -1 on invalid arguments or non-positive-definite covariance.
 */
#define DEFINE_RMVNORM_INTERNAL(MU_AS, SIGMA_AS, OUT_AS) \
__attribute__((overloadable)) \
static inline int rmvnorm_internal(MU_AS const real *mu, SIGMA_AS real *Sigma_L, int dim, \
                                   OUT_AS real *out_vector, RNG_PROTOTYPE) { \
    if (core_cholesky_compact(Sigma_L, dim) != 0) return -1; \
    for (int i = 0; i < dim; i++) out_vector[i] = mu[i]; \
    for (int j = 0; j < dim; j++) { \
        real z_j = rnorm_internal((real)0.0f, (real)1.0f, RNG_01_ARGS); \
        real diag_sq = Sigma_L[j * dim + j]; \
        for (int k = 0; k < j; k++) { \
            real l_jk = Sigma_L[j * dim + k]; \
            diag_sq -= l_jk * l_jk; \
        } \
        real l_jj = sqrt(fmax(diag_sq, (real)0.0f)); \
        out_vector[j] += l_jj * z_j; \
        for (int i = j + 1; i < dim; i++) { \
            out_vector[i] += Sigma_L[i * dim + j] * z_j; \
        } \
    } \
    return 0; \
}

// Instantiate all required combinations:
DEFINE_RMVNORM_INTERNAL(__private, __private, __private)
DEFINE_RMVNORM_INTERNAL(__global,  __global,  __global)
DEFINE_RMVNORM_INTERNAL(__global,  __global,  __private)
DEFINE_RMVNORM_INTERNAL(__private, __global,  __private)

#define rmvnorm(mu, Sigma_L, dim, out_vector)                           \
    rmvnorm_internal((mu), (Sigma_L), (dim), (out_vector), RNG_ARGS)
  
/**
 * @brief Evaluates the probability density function (or log-density) of MVN(mu, Sigma).
 *
 * Lazily factorizes `Sigma_L` if dirty, solves L * y = (x - @f$ \mu @f$) via forward substitution
 * in `workspace`, and computes -0.5 * (d * log(2@f$ \pi @f$) + log|@f$ \Sigma @f$| + y^T y).
 *
 * @param x         Evaluation point vector of length `dim`.
 * @param mu        Mean vector of length `dim`.
 * @param Sigma_L   Compact covariance/Cholesky buffer of length `dim * dim + 1`.
 * @param dim       Vector dimension (positive integer).
 * @param log_pdf   If non-zero, returns log-density; otherwise returns density.
 * @param workspace Scratch buffer of length `dim` for forward substitution.
 * @return Density or log-density value, or NAN if `Sigma_L` is not positive-definite.
 */
#define DEFINE_DMVNORM(X_AS, MU_AS, SIGMA_AS, WS_AS) \
__attribute__((overloadable)) \
static inline real dmvnorm(X_AS const real *x, MU_AS const real *mu, SIGMA_AS real *Sigma_L, \
                           int dim, int log_pdf, WS_AS real *workspace) { \
    if (core_cholesky_compact(Sigma_L, dim) != 0) return (real)NAN; \
    real log_det_sigma = (real)0.0f; \
    for (int i = 0; i < dim; ++i) { \
        real diag_sq = Sigma_L[i * dim + i]; \
        for (int k = 0; k < i; ++k) { \
            real l_ik = Sigma_L[i * dim + k]; \
            diag_sq -= l_ik * l_ik; \
        } \
        if (diag_sq <= (real)GPGPU_EPSILON) return log_pdf ? (real)-INFINITY : (real)0.0f; \
        real l_ii = sqrt(diag_sq); \
        log_det_sigma += log(diag_sq); \
        real sum = x[i] - mu[i]; \
        for (int j = 0; j < i; ++j) { \
            sum -= Sigma_L[i * dim + j] * workspace[j]; \
        } \
        workspace[i] = sum / l_ii; \
    } \
    real mahalanobis = (real)0.0f; \
    for (int i = 0; i < dim; ++i) { \
        mahalanobis += workspace[i] * workspace[i]; \
    } \
    real res = (real)-0.5f * ((real)dim * log((real)2.0f * (real)M_PI) + log_det_sigma + mahalanobis); \
    return log_pdf ? res : exp(res); \
}

DEFINE_DMVNORM(__private, __private, __private, __private)
DEFINE_DMVNORM(__global,  __global,  __global,  __private)
DEFINE_DMVNORM(__private, __global,  __global,  __private)
DEFINE_DMVNORM(__global,  __private, __private, __private)

// =========================================================================
// MULTIVARIATE NORMAL CDF (pmvnorm via Device-Level Monte Carlo)
// =========================================================================

/**
 * @brief Estimates the Multivariate Normal rectangle probability P(lower <= X <= upper) via Monte Carlo.
 *
 * Uses column-by-column calculation without a fixed dimension buffer (arbitrary dim)
 * and cancels rejected samples immediately via early exit.
 *
 * @param lower Lower integration limits [dim] (may contain -INFINITY)
 * @param upper Upper integration limits [dim] (may contain +INFINITY)
 * @param mu mean vector [dim]
 * @param Sigma_L Compact Covariance/Cholesky Matrix [dim * dim + 1]
 * @param dim dimension
 * @param n_samples Number of Monte Carlo samples within this thread
 * @param workspace Temporary buffer of length [dim] (in __private or __global storage)
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Estimated probability in, or NAN on invalid parameters.
 */
#define DEFINE_PMVNORM_INTERNAL(BOUND_AS, MU_AS, SIGMA_AS, WS_AS) \
__attribute__((overloadable)) \
static inline real pmvnorm_internal(BOUND_AS const real *lower, BOUND_AS const real *upper, \
                                    MU_AS const real *mu, SIGMA_AS real *Sigma_L, \
                                    int dim, int n_samples, WS_AS real *workspace, \
                                    RNG_PROTOTYPE) { \
    if (n_samples <= 0) return (real)NAN; \
    if (core_cholesky_compact(Sigma_L, dim) != 0) return (real)NAN; \
    int hits = 0; \
    for (int s = 0; s < n_samples; ++s) { \
        for (int i = 0; i < dim; ++i) { \
            workspace[i] = mu[i]; \
        } \
        int inside = 1; \
        for (int j = 0; j < dim; ++j) { \
            real z_j = rnorm_internal((real)0.0f, (real)1.0f, RNG_01_ARGS); \
            real diag_sq = Sigma_L[j * dim + j]; \
            for (int k = 0; k < j; ++k) { \
                real l_jk = Sigma_L[j * dim + k]; \
                diag_sq -= l_jk * l_jk; \
            } \
            real l_jj = sqrt(fmax(diag_sq, (real)0.0f)); \
            /* Component j is completely calculated after column j! */ \
            real x_j = workspace[j] + l_jj * z_j; \
            if (x_j < lower[j] || x_j > upper[j]) { \
                inside = 0; \
                break; /* Early exit: Rest of the columns no longer need to be calculated! */ \
            } \
            for (int i = j + 1; i < dim; ++i) { \
                workspace[i] += Sigma_L[i * dim + j] * z_j; \
            } \
        } \
        if (inside) { \
            hits++; \
        } \
    } \
    return (real)hits / (real)n_samples; \
}

// Instantiate key address space combinations for OpenCL 1.2
DEFINE_PMVNORM_INTERNAL(__private, __private, __private, __private)
DEFINE_PMVNORM_INTERNAL(__global,  __global,  __global,  __private)
DEFINE_PMVNORM_INTERNAL(__private, __global,  __global,  __private)
DEFINE_PMVNORM_INTERNAL(__global,  __private, __private, __private)
DEFINE_PMVNORM_INTERNAL(__private, __private, __global,  __private)

// macro matching rnorm / rmvnorm (hides &idx and mt)
#define pmvnorm(lower, upper, mu, Sigma_L, dim, n_samples, workspace) \
    pmvnorm_internal((lower), (upper), (mu), (Sigma_L), (dim), (n_samples), (workspace), RNG_ARGS)


// =========================================================================
// MULTIVARIATE NORMAL QUANTILE (qmvnorm - 100% OpenCL, compatible with mvtnorm)
// tail_mode: 0 = "lower.tail", 1 = "upper.tail", 2 = "both.tails"
// =========================================================================

/**
 * @brief Computes equicoordinate quantiles of the Multivariate Normal distribution (compatible with `mvtnorm::qmvnorm`).
 *
 * Brackets the quantile search range using univariate normal bounds and runs 18 bisection
 * iterations calling `pmvnorm_internal` on the GPU.
 *
 * @param p             Target probability level in.
 * @param mu            Mean vector of length `dim`.
 * @param Sigma_L       Compact covariance/Cholesky buffer of length `dim * dim + 1`.
 * @param dim           Vector dimension (positive integer).
 * @param tail_mode     0 = `lower.tail` P(X <= q), 1 = `upper.tail` P(X >= q), 2 = `both.tails` P(-q <= X <= q).
 * @param n_samples     Number of Monte Carlo samples per bisection step.
 * @param ws_lower      Scratch buffer of length `dim` for lower bounds.
 * @param ws_upper      Scratch buffer of length `dim` for upper bounds.
 * @param ws_pmv        Scratch buffer of length `dim` passed to `pmvnorm_internal`.
 * @param RNG_PROTOTYPE Generator state arguments injected by macro.
 * @return Estimated equicoordinate quantile q.
 */
#define DEFINE_QMVNORM_INTERNAL(MU_AS, SIGMA_AS, WS_AS) \
__attribute__((overloadable)) \
static inline real qmvnorm_internal(real p, MU_AS const real *mu, SIGMA_AS real *Sigma_L, \
                                    int dim, int tail_mode, int n_samples, \
                                    WS_AS real *ws_lower, WS_AS real *ws_upper, WS_AS real *ws_pmv, \
                                    RNG_PROTOTYPE) { \
    if (p < (real)0.0f || p > (real)1.0f || dim <= 0 || n_samples <= 0) return (real)NAN; \
    if (p == (real)0.0f) return (tail_mode == 2) ? (real)0.0f : (real)-INFINITY; \
    if (p == (real)1.0f) return (real)INFINITY; \
    if (core_cholesky_compact(Sigma_L, dim) != 0) return (real)NAN; \
    /* 1. Determine safe search interval from min/max(mu) and max(sd) */ \
    real min_mu = mu[0]; \
    real max_mu = mu[0]; \
    real max_abs_mu = fabs(mu[0]); \
    real max_sd = (real)0.0f; \
    for (int i = 0; i < dim; ++i) { \
        if (mu[i] < min_mu) min_mu = mu[i]; \
        if (mu[i] > max_mu) max_mu = mu[i]; \
        if (fabs(mu[i]) > max_abs_mu) max_abs_mu = fabs(mu[i]); \
        real sd = sqrt(fmax(Sigma_L[i * dim + i], (real)GPGPU_EPSILON)); \
        if (sd > max_sd) max_sd = sd; \
    } \
    real p_uni = (tail_mode == 2) ? ((real)0.5f + (real)0.5f * pow(p, (real)1.0f / (real)dim)) \
                                  : pow(p, (real)1.0f / (real)dim); \
    real z_abs = fabs(qnorm(p_uni, (real)0.0f, (real)1.0f)) + (real)2.5f; \
    real low, high; \
    if (tail_mode == 2) { \
        low  = (real)0.0f; \
        high = max_abs_mu + z_abs * max_sd; \
    } else { \
        low  = min_mu - z_abs * max_sd; \
        high = max_mu + z_abs * max_sd; \
    } \
    /* 2. Bisection on the GPU (18 steps) */ \
    for (int iter = 0; iter < 18; ++iter) { \
        real mid = (real)0.5f * (low + high); \
        for (int i = 0; i < dim; ++i) { \
            if (tail_mode == 0) {        /* lower.tail: P(X <= q) = p */ \
                ws_lower[i] = (real)-INFINITY; \
                ws_upper[i] = mid; \
            } else if (tail_mode == 1) { /* upper.tail: P(X >= q) = p */ \
                ws_lower[i] = mid; \
                ws_upper[i] = (real)INFINITY; \
            } else {                     /* both.tails: P(-q <= X <= q) = p */ \
                ws_lower[i] = -mid; \
                ws_upper[i] = mid; \
            } \
        } \
        real est_p = pmvnorm_internal(ws_lower, ws_upper, mu, Sigma_L, dim, n_samples, ws_pmv, RNG_01_ARGS); \
        /* Attention: with upper.tail (tail_mode == 1) est_p is monotonically FALLING in mid! */ \
        if (tail_mode == 1) { \
            if (est_p > p) low = mid; \
            else           high = mid; \
        } else { \
            if (est_p < p) low = mid; \
            else           high = mid; \
        } \
    } \
    return (real)0.5f * (low + high); \
}

DEFINE_QMVNORM_INTERNAL(__private, __private, __private)
DEFINE_QMVNORM_INTERNAL(__global,  __global,  __private)
DEFINE_QMVNORM_INTERNAL(__private, __global,  __private)

#define qmvnorm(p, mu, Sigma_L, dim, tail_mode, n_samples, ws_l, ws_u, ws_p) \
    qmvnorm_internal((p), (mu), (Sigma_L), (dim), (tail_mode), (n_samples), (ws_l), (ws_u), (ws_p), RNG_ARGS)
