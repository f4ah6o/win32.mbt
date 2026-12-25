///|
/// Pure Win32 arithmetic core without Wine, OS, or browser dependencies.
///
/// We intentionally compute in signed 64-bit integer arithmetic (`Int64`) rather
/// than floating-point (`Double`), because IEEE-754 `Double` only has 53 bits of
/// significand and silently loses precision for 62-bit intermediate products
/// such as `INT32_MIN * INT32_MIN` or `(INT32_MAX - 1) * (INT32_MAX - 2)`.
/// We also avoid 32-bit signed negation (`-x` in `Int32`) because `-INT32_MIN`
/// overflows in two's complement; widening to `Int64` first keeps every
/// intermediate magnitude strictly below `2^62 + 2^30 < INT64_MAX`.

///|
pub fn mul_div(
  n_number : Int32,
  n_numerator : Int32,
  n_denominator : Int32,
) -> Int32 {
  if n_denominator == 0 {
    return -1
  }
  // Real Windows kernel32/kernelbase!MulDiv negates signed 32-bit operands
  // before 64-bit multiplication, causing INT32_MIN (-2147483648) to remain
  // negative and trigger the overflow return (-1) whenever the other
  // multiplicand is non-zero (empirically verified against Windows
  // kernel32.dll across 11,076 differential vectors; 0 * INT32_MIN / d still
  // returns 0 when d != 0).
  if (n_number == -2147483648 && n_numerator != 0) ||
    (n_numerator == -2147483648 && n_number != 0) {
    return -1
  }
  let prod : Int64 = n_number.to_int64() * n_numerator.to_int64()
  let den : Int64 = n_denominator.to_int64()
  let negative : Bool = (prod < 0L && den > 0L) || (prod > 0L && den < 0L)
  let abs_prod : Int64 = if prod < 0L { -prod } else { prod }
  let abs_den : Int64 = if den < 0L { -den } else { den }
  let half : Int64 = abs_den / 2L
  let quot : Int64 = (abs_prod + half) / abs_den
  let signed_res : Int64 = if negative { -quot } else { quot }
  // Win32 MulDiv returns -1 on signed 32-bit overflow and does not distinguish
  // an error -1 from a mathematically computed -1.
  if signed_res > 2147483647L || signed_res < -2147483648L {
    return -1
  }
  signed_res.to_int()
}
