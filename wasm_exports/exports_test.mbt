///|
test "wasm_exports mul_div and monotonic clock exports behave consistently" {
  assert_eq(win32_mul_div(3, 5, 2), 8)
  assert_eq(win32_mul_div(-3, 5, 2), -8)
  assert_eq(win32_mul_div(1, 1, 0), -1)

  win32_tick_reset(0xFFFF_FFFEUL)
  assert_eq(win32_get_tick_count(), 0xFFFF_FFFEU)
  win32_tick_advance(4UL)
  assert_eq(win32_get_tick_count(), 2U)
  assert_eq(win32_get_tick_count64(), 0x1_0000_0002UL)
}
