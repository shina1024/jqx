///|
fn math_extra_pi() -> Double {
  3.14159265358979323846
}

///|
fn math_extra_sqrt_two_over_pi() -> Double {
  0.79788456080286535587989211986876
}

///|
fn math_extra_abs(x : Double) -> Double {
  if x == 0.0 {
    0.0
  } else if x < 0.0 {
    -x
  } else {
    x
  }
}

///|
fn math_extra_nan() -> Double {
  @double.infinity - @double.infinity
}

///|
fn math_extra_exp2(x : Double) -> Double {
  @math.pow(2.0, x)
}

///|
fn math_extra_exp10(x : Double) -> Double {
  @math.pow(10.0, x)
}

///|
fn math_extra_log1p(x : Double) -> Double {
  @math.ln_1p(x)
}

///|
fn math_extra_logb(x : Double) -> Double {
  if x.is_nan() {
    return x
  }
  if x == 0.0 {
    return @double.neg_infinity
  }
  if x.is_inf() {
    return @double.infinity
  }
  let (_, exp) = math_extra_frexp(x)
  exp - 1.0
}

///|
fn math_extra_rint(x : Double) -> Double {
  if !x.is_finite() {
    return x
  }
  let f = x.floor()
  let diff = x - f
  let rounded = if diff < 0.5 {
    f
  } else if diff > 0.5 {
    f + 1.0
  } else {
    let half = f / 2.0
    if half.floor() == half {
      f
    } else {
      f + 1.0
    }
  }
  if rounded == 0.0 && x < 0.0 {
    -0.0
  } else {
    rounded
  }
}

///|
fn math_extra_nearbyint(x : Double) -> Double {
  math_extra_rint(x)
}

///|
fn math_extra_significand(x : Double) -> Double {
  if x.is_nan() || x.is_inf() || x == 0.0 {
    return x
  }
  let (fraction, _) = math_extra_frexp(x)
  fraction * 2.0
}

///|
fn math_extra_copysign(x : Double, y : Double) -> Double {
  let sign_mask : UInt64 = 0x8000000000000000UL
  let mag_mask : UInt64 = 0x7FFFFFFFFFFFFFFFUL
  let sign = y.reinterpret_as_uint64() & sign_mask
  let mag = x.reinterpret_as_uint64() & mag_mask
  (sign | mag).reinterpret_as_double()
}

///|
fn math_extra_fdim(x : Double, y : Double) -> Double {
  if x.is_nan() || y.is_nan() {
    return math_extra_nan()
  }
  let diff = x - y
  if diff.is_nan() {
    diff
  } else if x > y {
    diff
  } else {
    0.0
  }
}

///|
fn math_extra_fmax(x : Double, y : Double) -> Double {
  if x.is_nan() {
    return y
  }
  if y.is_nan() {
    return x
  }
  if x == 0.0 && y == 0.0 {
    if (x.reinterpret_as_uint64() & 0x8000000000000000UL) == 0UL {
      return x
    }
    return y
  }
  if x > y {
    x
  } else {
    y
  }
}

///|
fn math_extra_fmin(x : Double, y : Double) -> Double {
  if x.is_nan() {
    return y
  }
  if y.is_nan() {
    return x
  }
  if x == 0.0 && y == 0.0 {
    if (x.reinterpret_as_uint64() & 0x8000000000000000UL) != 0UL {
      return x
    }
    return y
  }
  if x < y {
    x
  } else {
    y
  }
}

///|
fn math_extra_fmod(x : Double, y : Double) -> Double {
  x.mod(y)
}

///|
fn math_extra_remainder(x : Double, y : Double) -> Double {
  if x.is_nan() || y.is_nan() || x.is_inf() || y == 0.0 {
    return math_extra_nan()
  }
  if y.is_inf() {
    return x
  }
  let quotient = math_extra_rint(x / y)
  x - quotient * y
}

///|
fn math_extra_drem(x : Double, y : Double) -> Double {
  math_extra_remainder(x, y)
}

///|
fn math_extra_scalbn_with_exponent(x : Double, exponent : Int32) -> Double {
  if x == 0.0 || x.is_nan() || x.is_inf() {
    return x
  }
  if exponent > 2000 {
    if x < 0.0 {
      @double.neg_infinity
    } else {
      @double.infinity
    }
  } else if exponent < -2000 {
    if x < 0.0 {
      -0.0
    } else {
      0.0
    }
  } else {
    @math.scalbn(x, exponent)
  }
}

///|
fn math_extra_ldexp(x : Double, y : Double) -> Double {
  if y.is_nan() {
    return y
  }
  if y > 2000.0 {
    math_extra_scalbn_with_exponent(x, 2001)
  } else if y < -2000.0 {
    math_extra_scalbn_with_exponent(x, -2001)
  } else {
    math_extra_scalbn_with_exponent(x, y.to_int())
  }
}

///|
fn math_extra_scalbln(x : Double, y : Double) -> Double {
  math_extra_ldexp(x, y)
}

///|
fn math_extra_scalb(x : Double, y : Double) -> Double {
  math_extra_ldexp(x, y)
}

///|
fn math_extra_nextafter(x : Double, y : Double) -> Double {
  if x.is_nan() || y.is_nan() {
    return math_extra_nan()
  }
  if x == y {
    return y
  }
  let sign_mask : UInt64 = 0x8000000000000000UL
  if x == 0.0 {
    let tiny = 1UL.reinterpret_as_double()
    if (y.reinterpret_as_uint64() & sign_mask) != 0UL {
      return -tiny
    }
    return tiny
  }
  let bits = x.reinterpret_as_uint64()
  let increase = if x > 0.0 { y > x } else { y < x }
  let next_bits = if increase { bits + 1UL } else { bits - 1UL }
  next_bits.reinterpret_as_double()
}

///|
fn math_extra_nexttoward(x : Double, y : Double) -> Double {
  math_extra_nextafter(x, y)
}

///|
fn math_extra_fma(x : Double, y : Double, z : Double) -> Double {
  x.fma(y, z)
}

///|
fn math_extra_frexp(x : Double) -> (Double, Double) {
  if x.is_nan() {
    return (x, 0.0)
  }
  if x.is_inf() {
    return (x, 0.0)
  }
  if x == 0.0 {
    return (x, 0.0)
  }
  let sign = if x < 0.0 { -1.0 } else { 1.0 }
  let magnitude = math_extra_abs(x)
  let bits = magnitude.reinterpret_as_uint64()
  let biased = ((bits >> 52) & 0x7FFUL).to_int()
  let mut exponent = 0
  let mut fraction = magnitude
  if biased == 0 {
    // Subnormal: normalize by repeated scaling.
    while fraction < 2.225073858507201e-308 {
      fraction *= 2.0
      exponent -= 1
    }
    let normalized_bits = fraction.reinterpret_as_uint64()
    let normalized_biased = ((normalized_bits >> 52) & 0x7FFUL).to_int()
    exponent += normalized_biased - 1022
    let mantissa_bits = normalized_bits & 0x000FFFFFFFFFFFFFUL
    let frac_bits = mantissa_bits | 0x3FE0000000000000UL
    return (sign * frac_bits.reinterpret_as_double(), exponent.to_double())
  }
  exponent = biased - 1022
  let mantissa_bits = bits & 0x000FFFFFFFFFFFFFUL
  let frac_bits = mantissa_bits | 0x3FE0000000000000UL
  (sign * frac_bits.reinterpret_as_double(), exponent.to_double())
}

///|
fn math_extra_modf(x : Double) -> (Double, Double) {
  if x.is_nan() {
    return (x, x)
  }
  if x.is_inf() {
    return (0.0, x)
  }
  let integral = x.trunc()
  (x - integral, integral)
}

///|
fn math_extra_erf_series(x : Double) -> Double {
  let x2 = x * x
  let mut term = x
  let mut sum = x
  let mut n = 0
  while n < 200 {
    let nf = n.to_double()
    let next = -term * x2 * (2.0 * nf + 1.0) / ((nf + 1.0) * (2.0 * nf + 3.0))
    sum += next
    term = next
    if math_extra_abs(term) <= math_extra_abs(sum) * 1.0e-17 {
      break
    }
    n += 1
  }
  sum * 2.0 / math_extra_pi().sqrt()
}

///|
fn math_extra_erfc_cf(x : Double) -> Double {
  let mut cf = 0.0
  let mut k = 160
  while k >= 1 {
    cf = k.to_double() / 2.0 / (x + cf)
    k -= 1
  }
  @math.exp(-x * x) / math_extra_pi().sqrt() / (x + cf)
}

///|
fn math_extra_erf(x : Double) -> Double {
  if x.is_nan() {
    return x
  }
  if x == 0.0 {
    return x
  }
  if x.is_inf() {
    if x > 0.0 {
      return 1.0
    }
    return -1.0
  }
  if x < 0.0 {
    return -math_extra_erf(-x)
  }
  if x <= 2.0 {
    math_extra_erf_series(x)
  } else {
    1.0 - math_extra_erfc_cf(x)
  }
}

///|
fn math_extra_erfc(x : Double) -> Double {
  if x.is_nan() {
    return x
  }
  if x == 0.0 {
    return 1.0
  }
  if x.is_inf() {
    if x > 0.0 {
      return 0.0
    }
    return 2.0
  }
  if x < 0.0 {
    return 2.0 - math_extra_erfc(-x)
  }
  if x <= 2.0 {
    1.0 - math_extra_erf_series(x)
  } else {
    math_extra_erfc_cf(x)
  }
}

///|
fn math_extra_lanczos_lgamma_positive(x : Double) -> Double {
  let coefficients : Array[Double] = [
    0.99999999999980993, 676.5203681218851, -1259.1392167224028, 771.32342877765313,
    -176.61502916214059, 12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6,
    1.5056327351493116e-7,
  ]
  let z = x - 1.0
  let mut a = coefficients[0]
  for i in 1..<coefficients.length() {
    a += coefficients[i] / (z + i.to_double())
  }
  let t = z + 7.5
  0.5 * @math.ln(2.0 * math_extra_pi()) +
  (z + 0.5) * @math.ln(t) -
  t +
  @math.ln(a)
}

///|
fn math_extra_lgamma(x : Double) -> Double {
  if x.is_nan() {
    return x
  }
  if x.is_inf() {
    return @double.infinity
  }
  if x <= 0.0 && x.floor() == x {
    return @double.infinity
  }
  if x == 1.0 || x == 2.0 {
    return 0.0
  }
  if x > 0.0 && x.floor() == x && x <= 171.0 {
    let mut sum = 0.0
    let mut k = 2.0
    while k < x {
      sum += @math.ln(k)
      k += 1.0
    }
    return sum
  }
  if x < 0.5 {
    @math.ln(math_extra_pi() / math_extra_abs(@math.sin(math_extra_pi() * x))) -
    math_extra_lgamma(1.0 - x)
  } else {
    math_extra_lanczos_lgamma_positive(x)
  }
}

///|
fn math_extra_tgamma(x : Double) -> Double {
  if x.is_nan() {
    return x
  }
  if x == 0.0 {
    return @double.infinity
  }
  if x < 0.0 && x.floor() == x {
    return math_extra_nan()
  }
  if x > 0.0 && x.floor() == x && x <= 171.0 {
    let mut product = 1.0
    let mut k = 2.0
    while k < x {
      product *= k
      k += 1.0
    }
    return product
  }
  let sign = if x < 0.0 && x.floor() != x {
    let whole = x.floor()
    if whole / 2.0 == (whole / 2.0).floor() {
      1.0
    } else {
      -1.0
    }
  } else {
    1.0
  }
  sign * @math.exp(math_extra_lgamma(x))
}

///|
fn math_extra_gamma(x : Double) -> Double {
  math_extra_tgamma(x)
}

///|
fn math_extra_lgamma_r(x : Double) -> (Double, Double) {
  let value = math_extra_lgamma(x)
  let sign = if x < 0.0 && x.floor() != x {
    let whole = x.floor()
    if whole / 2.0 == (whole / 2.0).floor() {
      1.0
    } else {
      -1.0
    }
  } else {
    1.0
  }
  (value, sign)
}

///|
fn math_extra_j0_series(x : Double) -> Double {
  let x2 = x * x / 4.0
  let mut term = 1.0
  let mut sum = 1.0
  let mut k = 1
  while k <= 200 {
    let kf = k.to_double()
    term *= -x2 / (kf * kf)
    sum += term
    if math_extra_abs(term) <= math_extra_abs(sum) * 1.0e-17 {
      break
    }
    k += 1
  }
  sum
}

///|
fn math_extra_j1_series(x : Double) -> Double {
  let x2 = x * x / 4.0
  let mut term = x / 2.0
  let mut sum = term
  let mut k = 1
  while k <= 200 {
    let kf = k.to_double()
    term *= -x2 / (kf * (kf + 1.0))
    sum += term
    if math_extra_abs(term) <= math_extra_abs(sum) * 1.0e-17 {
      break
    }
    k += 1
  }
  sum
}

///|
fn math_extra_y0_series(x : Double) -> Double {
  let x2 = x * x / 4.0
  let j0 = math_extra_j0_series(x)
  let mut harmonic = 0.0
  let mut term = 1.0
  let mut sum = 0.0
  let mut k = 1
  while k <= 200 {
    let kf = k.to_double()
    term *= -x2 / (kf * kf)
    harmonic += 1.0 / kf
    sum += -term * harmonic
    if math_extra_abs(term) <= 1.0e-18 {
      break
    }
    k += 1
  }
  let euler_gamma = 0.5772156649015328606
  2.0 / math_extra_pi() * ((@math.ln(x / 2.0) + euler_gamma) * j0 + sum)
}

///|
fn math_extra_y1_series(x : Double) -> Double {
  let x2 = x * x / 4.0
  let j1 = math_extra_j1_series(x)
  let mut harmonic = 0.0
  let mut harmonic_next = 1.0
  let mut term = x / 2.0
  let mut sum = term * (harmonic + harmonic_next)
  let mut k = 1
  while k <= 200 {
    let kf = k.to_double()
    term *= -x2 / (kf * (kf + 1.0))
    harmonic += 1.0 / kf
    harmonic_next = harmonic + 1.0 / (kf + 1.0)
    sum += term * (harmonic + harmonic_next)
    if math_extra_abs(term) <= 1.0e-18 {
      break
    }
    k += 1
  }
  let euler_gamma = 0.5772156649015328606
  2.0 / math_extra_pi() * (@math.ln(x / 2.0) + euler_gamma) * j1 -
  2.0 / (math_extra_pi() * x) -
  sum / math_extra_pi()
}

///|
fn math_extra_bessel_asymptotic(n : Int32, x : Double) -> (Double, Double) {
  let mu = 4.0 * n.to_double() * n.to_double()
  let omega = x - (n.to_double() / 2.0 + 0.25) * math_extra_pi()
  let t = mu - 1.0
  let x8 = 8.0 * x
  let x8_2 = x8 * x8
  let p = 1.0 -
    t * (mu - 9.0) / (2.0 * x8_2) +
    t * (mu - 9.0) * (mu - 25.0) * (mu - 49.0) / (24.0 * x8_2 * x8_2)
  let q = t / x8 - t * (mu - 9.0) * (mu - 25.0) / (6.0 * x8_2 * x8)
  let amp = math_extra_sqrt_two_over_pi() / x.sqrt()
  (
    amp * (p * @math.cos(omega) - q * @math.sin(omega)),
    amp * (p * @math.sin(omega) + q * @math.cos(omega)),
  )
}

///|
fn math_extra_j0(x : Double) -> Double {
  if x.is_nan() {
    return x
  }
  if x.is_inf() {
    return 0.0
  }
  if math_extra_abs(x) <= 16.0 {
    math_extra_j0_series(x)
  } else if x > 0.0 {
    math_extra_bessel_asymptotic(0, x).0
  } else {
    math_extra_bessel_asymptotic(0, -x).0
  }
}

///|
fn math_extra_j1(x : Double) -> Double {
  if x.is_nan() {
    return x
  }
  if x.is_inf() {
    return 0.0
  }
  if math_extra_abs(x) <= 16.0 {
    math_extra_j1_series(x)
  } else if x > 0.0 {
    math_extra_bessel_asymptotic(1, x).0
  } else {
    -math_extra_bessel_asymptotic(1, -x).0
  }
}

///|
fn math_extra_y0(x : Double) -> Double {
  if x.is_nan() {
    return x
  }
  if x < 0.0 {
    return math_extra_nan()
  }
  if x == 0.0 {
    return @double.neg_infinity
  }
  if x.is_inf() {
    return 0.0
  }
  if x <= 16.0 {
    math_extra_y0_series(x)
  } else {
    math_extra_bessel_asymptotic(0, x).1
  }
}

///|
fn math_extra_y1(x : Double) -> Double {
  if x.is_nan() {
    return x
  }
  if x < 0.0 {
    return math_extra_nan()
  }
  if x == 0.0 {
    return @double.neg_infinity
  }
  if x.is_inf() {
    return 0.0
  }
  if x <= 16.0 {
    math_extra_y1_series(x)
  } else {
    math_extra_bessel_asymptotic(1, x).1
  }
}

///|
fn math_extra_jn(n : Double, x : Double) -> Double {
  let order = n.to_int()
  if order == 0 {
    return math_extra_j0(x)
  }
  if order == 1 {
    return math_extra_j1(x)
  }
  let negative = order < 0
  let abs_order = if negative { -order } else { order }
  let value = if abs_order == 0 {
    math_extra_j0(x)
  } else if abs_order == 1 {
    math_extra_j1(x)
  } else if x == 0.0 {
    0.0
  } else {
    let mut prev = math_extra_j0(x)
    let mut current = math_extra_j1(x)
    let mut k = 1
    while k < abs_order {
      let kf = k.to_double()
      let next = 2.0 * kf / x * current - prev
      prev = current
      current = next
      k += 1
    }
    current
  }
  if negative && abs_order % 2 == 1 {
    -value
  } else {
    value
  }
}

///|
fn math_extra_yn(n : Double, x : Double) -> Double {
  let order = n.to_int()
  if order == 0 {
    return math_extra_y0(x)
  }
  if order == 1 {
    return math_extra_y1(x)
  }
  let negative = order < 0
  let abs_order = if negative { -order } else { order }
  let value = if abs_order == 0 {
    math_extra_y0(x)
  } else if abs_order == 1 {
    math_extra_y1(x)
  } else if x == 0.0 {
    @double.neg_infinity
  } else if x < 0.0 {
    math_extra_nan()
  } else {
    let mut prev = math_extra_y0(x)
    let mut current = math_extra_y1(x)
    let mut k = 1
    while k < abs_order {
      let kf = k.to_double()
      let next = 2.0 * kf / x * current - prev
      prev = current
      current = next
      k += 1
    }
    current
  }
  if negative && abs_order % 2 == 1 {
    -value
  } else {
    value
  }
}
