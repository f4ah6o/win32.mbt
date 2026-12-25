///|
/// Win64 x64 ABI adapter for guest-to-host Win32 API dispatch.
///
/// Design invariants:
/// 1. Guest virtual addresses are wrapped in `GuestAddr` and never cast to host pointers.
/// 2. Unsupported or disabled APIs return `FallbackToGuest` BEFORE mutating any
///    register or state, preventing partial side effects.
/// 3. Once a host call commits its result, `committed` marks the invocation as
///    non-replayable so a post-call exception cannot trigger double execution.
/// 4. Unimplemented APIs never return synthetic success values.

///|
#derive(Eq, Debug)
pub(all) struct GuestAddr {
  addr : UInt64
}

///|
#derive(Eq, Debug)
pub(all) struct Win64Regs {
  rax : UInt64
  rcx : UInt64
  rdx : UInt64
  r8 : UInt64
  r9 : UInt64
  rbx : UInt64
  rbp : UInt64
  rdi : UInt64
  rsi : UInt64
  rsp : UInt64
  r12 : UInt64
  r13 : UInt64
  r14 : UInt64
  r15 : UInt64
  return_addr : GuestAddr
}

///|
#derive(Eq, Debug)
pub(all) enum DispatchResult {
  Handled(Win64Regs)
  FallbackToGuest(String)
}

///|
pub struct CallGuard {
  mut committed : Bool
}

///|
pub fn CallGuard::new() -> CallGuard {
  { committed: false, }
}

///|
pub fn CallGuard::is_committed(self : CallGuard) -> Bool {
  self.committed
}

///|
/// Extracts a signed 32-bit Win64 register argument from the low 32 bits of a
/// 64-bit general-purpose register (ignoring upper undefined bits per Win64 ABI).
pub fn arg_i32(reg : UInt64) -> Int32 {
  reg.to_uint().reinterpret_as_int()
}

///|
/// Encodes a signed 32-bit return value into RAX.
/// We zero-extend the 32-bit bit pattern to 64 bits (matching standard x64
/// `mov eax, ...` behavior) without relying on callers inspecting upper 32 bits.
pub fn ret_i32(value : Int32) -> UInt64 {
  value.reinterpret_as_uint().to_uint64()
}

///|
/// Dispatches an opt-in Win64 API call.
/// Only `kernel32!MulDiv` is enabled for runtime dispatch; stateful APIs
/// (`GetTickCount`, `GetTickCount64`, `GetLastError`, `SetLastError`) explicitly
/// fall back to the guest runtime until clock origin / TEB sharing is established.
pub fn dispatch_win64(
  dll : String,
  symbol : String,
  regs : Win64Regs,
  guard_state : CallGuard,
) -> DispatchResult {
  if guard_state.committed {
    return FallbackToGuest("already_committed_no_double_exec")
  }
  if regs.return_addr.addr == 0UL {
    return FallbackToGuest("invalid_return_address")
  }
  if (regs.rsp & 0xFUL) != 8UL {
    return FallbackToGuest("misaligned_win64_entry_rsp")
  }
  let dll_lower = dll.to_lower()
  if (dll_lower == "kernel32.dll" || dll_lower == "kernelbase.dll") &&
    symbol == "MulDiv" {
    let a = arg_i32(regs.rcx)
    let b = arg_i32(regs.rdx)
    let c = arg_i32(regs.r8)
    let out = @core.mul_div(a, b, c)
    let next : Win64Regs = { ..regs, rax: ret_i32(out), }
    guard_state.committed = true
    return Handled(next)
  }
  FallbackToGuest("unsupported_or_disabled_api")
}
