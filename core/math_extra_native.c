#include "moonbit.h"

#include <math.h>
#include <stdint.h>
#include <string.h>

#ifdef _WIN32
#define JQX_J0(x) _j0(x)
#define JQX_J1(x) _j1(x)
#define JQX_JN(n, x) _jn((int)(n), (x))
#define JQX_Y0(x) _y0(x)
#define JQX_Y1(x) _y1(x)
#define JQX_YN(n, x) _yn((int)(n), (x))
#else
#define JQX_J0(x) j0(x)
#define JQX_J1(x) j1(x)
#define JQX_JN(n, x) jn((int)(n), (x))
#define JQX_Y0(x) y0(x)
#define JQX_Y1(x) y1(x)
#define JQX_YN(n, x) yn((int)(n), (x))
#endif

#define JQX_UNARY(name, expr) \
MOONBIT_FFI_EXPORT double jqx_math_##name(double x) { return (expr); }

#define JQX_BINARY(name, expr) \
MOONBIT_FFI_EXPORT double jqx_math_##name(double x, double y) { return (expr); }

MOONBIT_FFI_EXPORT double jqx_math_exp2(double x) { return exp2(x); }
MOONBIT_FFI_EXPORT double jqx_math_exp10(double x) { return pow(10.0, x); }
MOONBIT_FFI_EXPORT double jqx_math_log1p(double x) { return log1p(x); }
MOONBIT_FFI_EXPORT double jqx_math_logb(double x) { return logb(x); }
MOONBIT_FFI_EXPORT double jqx_math_rint(double x) { return rint(x); }
MOONBIT_FFI_EXPORT double jqx_math_nearbyint(double x) { return nearbyint(x); }
MOONBIT_FFI_EXPORT double jqx_math_tgamma(double x) { return tgamma(x); }
MOONBIT_FFI_EXPORT double jqx_math_gamma(double x) { return tgamma(x); }
MOONBIT_FFI_EXPORT double jqx_math_lgamma(double x) { return lgamma(x); }
MOONBIT_FFI_EXPORT double jqx_math_erf(double x) { return erf(x); }
MOONBIT_FFI_EXPORT double jqx_math_erfc(double x) { return erfc(x); }
MOONBIT_FFI_EXPORT double jqx_math_j0(double x) { return JQX_J0(x); }
MOONBIT_FFI_EXPORT double jqx_math_j1(double x) { return JQX_J1(x); }
MOONBIT_FFI_EXPORT double jqx_math_y0(double x) { return JQX_Y0(x); }
MOONBIT_FFI_EXPORT double jqx_math_y1(double x) { return JQX_Y1(x); }
MOONBIT_FFI_EXPORT double jqx_math_significand(double x) {
  int exponent = 0;
  return 2.0 * frexp(x, &exponent);
}

MOONBIT_FFI_EXPORT double jqx_math_copysign(double x, double y) {
  return copysign(x, y);
}
MOONBIT_FFI_EXPORT double jqx_math_drem(double x, double y) {
  return remainder(x, y);
}
MOONBIT_FFI_EXPORT double jqx_math_fdim(double x, double y) {
  return fdim(x, y);
}
MOONBIT_FFI_EXPORT double jqx_math_fmax(double x, double y) {
  return fmax(x, y);
}
MOONBIT_FFI_EXPORT double jqx_math_fmin(double x, double y) {
  return fmin(x, y);
}
MOONBIT_FFI_EXPORT double jqx_math_fmod(double x, double y) {
  return fmod(x, y);
}
MOONBIT_FFI_EXPORT double jqx_math_ldexp(double x, double y) {
  return ldexp(x, (int)y);
}
MOONBIT_FFI_EXPORT double jqx_math_nextafter(double x, double y) {
  return nextafter(x, y);
}
MOONBIT_FFI_EXPORT double jqx_math_nexttoward(double x, double y) {
  return nexttoward(x, (long double)y);
}
MOONBIT_FFI_EXPORT double jqx_math_remainder(double x, double y) {
  return remainder(x, y);
}
MOONBIT_FFI_EXPORT double jqx_math_scalb(double x, double y) {
  return scalbn(x, (int)y);
}
MOONBIT_FFI_EXPORT double jqx_math_scalbln(double x, double y) {
  return scalbln(x, (long)y);
}
MOONBIT_FFI_EXPORT double jqx_math_jn(double n, double x) {
  return JQX_JN(n, x);
}
MOONBIT_FFI_EXPORT double jqx_math_yn(double n, double x) {
  return JQX_YN(n, x);
}
MOONBIT_FFI_EXPORT double jqx_math_fma(double x, double y, double z) {
  return fma(x, y, z);
}

MOONBIT_FFI_EXPORT void jqx_math_frexp(double x, moonbit_bytes_t out) {
  int exponent = 0;
  double fraction = frexp(x, &exponent);
  double values[2] = { fraction, (double)exponent };
  memcpy(out, values, sizeof(values));
}

MOONBIT_FFI_EXPORT void jqx_math_modf(double x, moonbit_bytes_t out) {
  double integral = 0.0;
  double fraction = modf(x, &integral);
  double values[2] = { fraction, integral };
  memcpy(out, values, sizeof(values));
}

MOONBIT_FFI_EXPORT void jqx_math_lgamma_r(double x, moonbit_bytes_t out) {
  double value = lgamma(x);
  double sign = 1.0;
  if (x < 0.0 && floor(x) != x) {
    double whole = floor(x);
    if (fmod(whole, 2.0) != 0.0) {
      sign = -1.0;
    }
  }
  double values[2] = { value, sign };
  memcpy(out, values, sizeof(values));
}
