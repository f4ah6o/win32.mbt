///|
/// Host-callable WebAssembly export boundary for Node.js and Chromium.
/// Only plain scalar types (`Int32`, `UInt32`, `UInt64`, `Unit`) cross the Wasm
/// boundary so the generated `.wasm` requires zero WASI or JS-string imports.

///|
let host_clock : @state.MonotonicClock = @state.MonotonicClock::new(0UL)

///|
pub fn win32_mul_div(
  n_number : Int32,
  n_numerator : Int32,
  n_denominator : Int32,
) -> Int32 {
  @core.mul_div(n_number, n_numerator, n_denominator)
}

///|
pub fn win32_tick_reset(initial_ms : UInt64) -> Unit {
  host_clock.reset(initial_ms)
}

///|
pub fn win32_tick_advance(delta_ms : UInt64) -> Unit {
  host_clock.advance(delta_ms)
}

///|
pub fn win32_get_tick_count() -> UInt32 {
  host_clock.get_tick_count()
}

///|
pub fn win32_get_tick_count64() -> UInt64 {
  host_clock.get_tick_count64()
}
