///|
test "monotonic clock wraps 32-bit GetTickCount while GetTickCount64 continues" {
  let clock = MonotonicClock::new(0xFFFF_FFF0UL)
  assert_eq(clock.get_tick_count(), 0xFFFF_FFF0U)
  assert_eq(clock.get_tick_count64(), 0xFFFF_FFF0UL)

  clock.advance(0x20UL)
  assert_eq(clock.get_tick_count(), 0x0000_0010U)
  assert_eq(clock.get_tick_count64(), 0x1_0000_0010UL)
}

///|
test "thread error table isolates GetLastError and SetLastError per guest thread" {
  let table = ThreadErrorTable::new()
  assert_eq(table.get_last_error(1U), 0U)
  assert_eq(table.get_last_error(2U), 0U)

  table.set_last_error(1U, 5U)
  table.set_last_error(2U, 2U)

  assert_eq(table.get_last_error(1U), 5U)
  assert_eq(table.get_last_error(2U), 2U)
  assert_eq(table.get_last_error(3U), 0U)
}
