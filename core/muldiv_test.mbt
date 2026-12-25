///|
test "mul_div returns -1 on zero denominator without trapping" {
  assert_eq(mul_div(10, 20, 0), -1)
  assert_eq(mul_div(0, 0, 0), -1)
  assert_eq(mul_div(-2147483648, 1, 0), -1)
}

///|
test "mul_div rounds exact halves away from zero for positive and negative values" {
  // Positive exact halves
  assert_eq(mul_div(1, 1, 2), 1)
  assert_eq(mul_div(3, 1, 2), 2)
  assert_eq(mul_div(-1, -1, 2), 1)
  assert_eq(mul_div(1, -1, -2), 1)
  // Negative exact halves
  assert_eq(mul_div(-1, 1, 2), -1)
  assert_eq(mul_div(1, -1, 2), -1)
  assert_eq(mul_div(1, 1, -2), -1)
  assert_eq(mul_div(-3, 1, 2), -2)
  // Non-half rounding
  assert_eq(mul_div(1, 1, 3), 0)
  assert_eq(mul_div(2, 1, 3), 1)
  assert_eq(mul_div(-1, 1, 3), 0)
  assert_eq(mul_div(-2, 1, 3), -1)
}

///|
test "mul_div preserves full 64-bit intermediate product before dividing" {
  assert_eq(mul_div(2000000000, 1000000000, 2000000000), 1000000000)
  assert_eq(mul_div(2147483647, 2147483647, 2147483647), 2147483647)
  assert_eq(mul_div(-2147483647, 2147483647, 2147483647), -2147483647)
}

///|
test "mul_div returns -1 on signed 32-bit overflow and preserves legitimate -1" {
  assert_eq(mul_div(2147483647, 2, 1), -1)
  assert_eq(mul_div(-2147483648, 2, 1), -1)
  assert_eq(mul_div(-2147483648, 1, -1), -1)
  assert_eq(mul_div(-2147483648, -2147483648, 1), -1)
  assert_eq(mul_div(-1, 1, 1), -1)
  assert_eq(mul_div(1, -1, 1), -1)
}

///|
test "mul_div matches Windows kernel32.dll on INT32_MIN operands" {
  // Windows kernel32.dll returns -1 when either multiplicand is INT32_MIN and
  // the other multiplicand is non-zero.
  assert_eq(mul_div(-2147483648, 1, 1), -1)
  assert_eq(mul_div(-2147483648, 1, 2), -1)
  assert_eq(mul_div(-2147483648, -1, 2), -1)
  assert_eq(mul_div(1, -2147483648, 2), -1)
  assert_eq(mul_div(-2147483648, -2147483648, -2147483648), -1)
  // Zero product with INT32_MIN still yields 0 when denominator != 0.
  assert_eq(mul_div(0, -2147483648, 1), 0)
  assert_eq(mul_div(-2147483648, 0, -2147483648), 0)
  // INT32_MIN denominator with non-INT32_MIN multiplicands rounds accurately.
  assert_eq(mul_div(1, 2147483647, -2147483648), -1)
  assert_eq(mul_div(1, -2147483647, -2147483648), 1)
}
