///|
/// Explicit execution state for stateful Win32 APIs (monotonic tick clock and
/// per-thread last-error storage).
///
/// We intentionally pass state explicitly instead of reading host wall-clock
/// time or global OS errno so that unit tests, wrap-around tests, and Wasm
/// execution remain deterministic and free of ambient host dependencies.

///|
pub struct MonotonicClock {
  mut elapsed_ms : UInt64
}

///|
pub fn MonotonicClock::new(initial_ms : UInt64) -> MonotonicClock {
  { elapsed_ms: initial_ms, }
}

///|
pub fn MonotonicClock::advance(
  self : MonotonicClock,
  delta_ms : UInt64,
) -> Unit {
  self.elapsed_ms = self.elapsed_ms + delta_ms
}

///|
pub fn MonotonicClock::reset(
  self : MonotonicClock,
  initial_ms : UInt64,
) -> Unit {
  self.elapsed_ms = initial_ms
}

///|
/// Models kernel32!GetTickCount64: monotonically increasing 64-bit millisecond counter.
pub fn MonotonicClock::get_tick_count64(self : MonotonicClock) -> UInt64 {
  self.elapsed_ms
}

///|
/// Models kernel32!GetTickCount: low 32 bits of the monotonic millisecond counter,
/// wrapping modulo 2^32 (~49.7 days).
pub fn MonotonicClock::get_tick_count(self : MonotonicClock) -> UInt32 {
  self.elapsed_ms.to_uint()
}

///|
/// Per-guest-thread LastError table.
///
/// NOTE: Runtime replacement of GetLastError/SetLastError is intentionally
/// disabled in capabilities.v1.json until the host can share the exact guest
/// TEB LastErrorValue slot (GS:[0x68] on x64) with Wine.
pub struct ThreadErrorTable {
  errors : Map[UInt32, UInt32]
}

///|
pub fn ThreadErrorTable::new() -> ThreadErrorTable {
  { errors: Map::new(), }
}

///|
pub fn ThreadErrorTable::get_last_error(
  self : ThreadErrorTable,
  thread_id : UInt32,
) -> UInt32 {
  match self.errors.get(thread_id) {
    Some(code) => code
    None => 0U
  }
}

///|
pub fn ThreadErrorTable::set_last_error(
  self : ThreadErrorTable,
  thread_id : UInt32,
  error_code : UInt32,
) -> Unit {
  self.errors.set(thread_id, error_code)
}
