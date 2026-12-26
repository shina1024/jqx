///|
extern "c" fn math_extra_exp2_ffi(x : Double) -> Double = "jqx_math_exp2"

///|
extern "c" fn math_extra_exp10_ffi(x : Double) -> Double = "jqx_math_exp10"

///|
extern "c" fn math_extra_log1p_ffi(x : Double) -> Double = "jqx_math_log1p"

///|
extern "c" fn math_extra_logb_ffi(x : Double) -> Double = "jqx_math_logb"

///|
extern "c" fn math_extra_rint_ffi(x : Double) -> Double = "jqx_math_rint"

///|
extern "c" fn math_extra_nearbyint_ffi(x : Double) -> Double = "jqx_math_nearbyint"

///|
extern "c" fn math_extra_tgamma_ffi(x : Double) -> Double = "jqx_math_tgamma"

///|
extern "c" fn math_extra_gamma_ffi(x : Double) -> Double = "jqx_math_gamma"

///|
extern "c" fn math_extra_lgamma_ffi(x : Double) -> Double = "jqx_math_lgamma"

///|
extern "c" fn math_extra_erf_ffi(x : Double) -> Double = "jqx_math_erf"

///|
extern "c" fn math_extra_erfc_ffi(x : Double) -> Double = "jqx_math_erfc"

///|
extern "c" fn math_extra_j0_ffi(x : Double) -> Double = "jqx_math_j0"

///|
extern "c" fn math_extra_j1_ffi(x : Double) -> Double = "jqx_math_j1"

///|
extern "c" fn math_extra_y0_ffi(x : Double) -> Double = "jqx_math_y0"

///|
extern "c" fn math_extra_y1_ffi(x : Double) -> Double = "jqx_math_y1"

///|
extern "c" fn math_extra_significand_ffi(x : Double) -> Double = "jqx_math_significand"

///|
extern "c" fn math_extra_copysign_ffi(x : Double, y : Double) -> Double = "jqx_math_copysign"

///|
extern "c" fn math_extra_drem_ffi(x : Double, y : Double) -> Double = "jqx_math_drem"

///|
extern "c" fn math_extra_fdim_ffi(x : Double, y : Double) -> Double = "jqx_math_fdim"

///|
extern "c" fn math_extra_fmax_ffi(x : Double, y : Double) -> Double = "jqx_math_fmax"

///|
extern "c" fn math_extra_fmin_ffi(x : Double, y : Double) -> Double = "jqx_math_fmin"

///|
extern "c" fn math_extra_fmod_ffi(x : Double, y : Double) -> Double = "jqx_math_fmod"

///|
extern "c" fn math_extra_ldexp_ffi(x : Double, y : Double) -> Double = "jqx_math_ldexp"

///|
extern "c" fn math_extra_nextafter_ffi(x : Double, y : Double) -> Double = "jqx_math_nextafter"

///|
extern "c" fn math_extra_nexttoward_ffi(x : Double, y : Double) -> Double = "jqx_math_nexttoward"

///|
extern "c" fn math_extra_remainder_ffi(x : Double, y : Double) -> Double = "jqx_math_remainder"

///|
extern "c" fn math_extra_scalb_ffi(x : Double, y : Double) -> Double = "jqx_math_scalb"

///|
extern "c" fn math_extra_scalbln_ffi(x : Double, y : Double) -> Double = "jqx_math_scalbln"

///|
extern "c" fn math_extra_jn_ffi(n : Double, x : Double) -> Double = "jqx_math_jn"

///|
extern "c" fn math_extra_yn_ffi(n : Double, x : Double) -> Double = "jqx_math_yn"

///|
extern "c" fn math_extra_fma_ffi(x : Double, y : Double, z : Double) -> Double = "jqx_math_fma"

///|
#borrow(out)
extern "c" fn math_extra_frexp_ffi(x : Double, out : Bytes) -> Unit = "jqx_math_frexp"

///|
#borrow(out)
extern "c" fn math_extra_modf_ffi(x : Double, out : Bytes) -> Unit = "jqx_math_modf"

///|
#borrow(out)
extern "c" fn math_extra_lgamma_r_ffi(x : Double, out : Bytes) -> Unit = "jqx_math_lgamma_r"

///|
fn math_extra_read_pair(out : Bytes) -> (Double, Double) {
  (
    out.unsafe_read_uint64_le(0).reinterpret_as_double(),
    out.unsafe_read_uint64_le(8).reinterpret_as_double(),
  )
}

///|
fn math_extra_exp2(x : Double) -> Double {
  math_extra_exp2_ffi(x)
}

///|
fn math_extra_exp10(x : Double) -> Double {
  math_extra_exp10_ffi(x)
}

///|
fn math_extra_log1p(x : Double) -> Double {
  math_extra_log1p_ffi(x)
}

///|
fn math_extra_logb(x : Double) -> Double {
  math_extra_logb_ffi(x)
}

///|
fn math_extra_rint(x : Double) -> Double {
  math_extra_rint_ffi(x)
}

///|
fn math_extra_nearbyint(x : Double) -> Double {
  math_extra_nearbyint_ffi(x)
}

///|
fn math_extra_tgamma(x : Double) -> Double {
  math_extra_tgamma_ffi(x)
}

///|
fn math_extra_gamma(x : Double) -> Double {
  math_extra_gamma_ffi(x)
}

///|
fn math_extra_lgamma(x : Double) -> Double {
  math_extra_lgamma_ffi(x)
}

///|
fn math_extra_erf(x : Double) -> Double {
  math_extra_erf_ffi(x)
}

///|
fn math_extra_erfc(x : Double) -> Double {
  math_extra_erfc_ffi(x)
}

///|
fn math_extra_j0(x : Double) -> Double {
  math_extra_j0_ffi(x)
}

///|
fn math_extra_j1(x : Double) -> Double {
  math_extra_j1_ffi(x)
}

///|
fn math_extra_y0(x : Double) -> Double {
  math_extra_y0_ffi(x)
}

///|
fn math_extra_y1(x : Double) -> Double {
  math_extra_y1_ffi(x)
}

///|
fn math_extra_significand(x : Double) -> Double {
  math_extra_significand_ffi(x)
}

///|
fn math_extra_copysign(x : Double, y : Double) -> Double {
  math_extra_copysign_ffi(x, y)
}

///|
fn math_extra_drem(x : Double, y : Double) -> Double {
  math_extra_drem_ffi(x, y)
}

///|
fn math_extra_fdim(x : Double, y : Double) -> Double {
  math_extra_fdim_ffi(x, y)
}

///|
fn math_extra_fmax(x : Double, y : Double) -> Double {
  math_extra_fmax_ffi(x, y)
}

///|
fn math_extra_fmin(x : Double, y : Double) -> Double {
  math_extra_fmin_ffi(x, y)
}

///|
fn math_extra_fmod(x : Double, y : Double) -> Double {
  math_extra_fmod_ffi(x, y)
}

///|
fn math_extra_ldexp(x : Double, y : Double) -> Double {
  math_extra_ldexp_ffi(x, y)
}

///|
fn math_extra_nextafter(x : Double, y : Double) -> Double {
  math_extra_nextafter_ffi(x, y)
}

///|
fn math_extra_nexttoward(x : Double, y : Double) -> Double {
  math_extra_nexttoward_ffi(x, y)
}

///|
fn math_extra_remainder(x : Double, y : Double) -> Double {
  math_extra_remainder_ffi(x, y)
}

///|
fn math_extra_scalb(x : Double, y : Double) -> Double {
  math_extra_scalb_ffi(x, y)
}

///|
fn math_extra_scalbln(x : Double, y : Double) -> Double {
  math_extra_scalbln_ffi(x, y)
}

///|
fn math_extra_jn(n : Double, x : Double) -> Double {
  math_extra_jn_ffi(n, x)
}

///|
fn math_extra_yn(n : Double, x : Double) -> Double {
  math_extra_yn_ffi(n, x)
}

///|
fn math_extra_fma(x : Double, y : Double, z : Double) -> Double {
  math_extra_fma_ffi(x, y, z)
}

///|
fn math_extra_frexp(x : Double) -> (Double, Double) {
  let out = Bytes::make(16, b'\x00')
  math_extra_frexp_ffi(x, out)
  math_extra_read_pair(out)
}

///|
fn math_extra_modf(x : Double) -> (Double, Double) {
  let out = Bytes::make(16, b'\x00')
  math_extra_modf_ffi(x, out)
  math_extra_read_pair(out)
}

///|
fn math_extra_lgamma_r(x : Double) -> (Double, Double) {
  let out = Bytes::make(16, b'\x00')
  math_extra_lgamma_r_ffi(x, out)
  math_extra_read_pair(out)
}
