///|
/// Win64 x64 ABI adapter for guest-to-host Win32 API dispatch.
///
/// Design invariants:
/// 1. Guest virtual addresses are wrapped in `GuestAddr` and never cast to host pointers.
/// 2. Unsupported or disabled APIs return `Delegatable` BEFORE mutating any
///    register or state, preventing partial side effects.
/// 3. Once a host call commits its result, `CallGuard` transitions to `Committed`
///    and blocks guest re-execution; any subsequent attempt on the same guard
///    returns `RejectedReentry` (never `Delegatable`), and any post-commit fault
///    returns `FailedPostCommit` with zero original-API re-execution.
/// 4. Valid subsequent calls must allocate a fresh `CallGuard`.
/// 5. A single function (`commit_and_return`) owns the commit + RAX write transition.

///|
#derive(Eq, Debug)
pub(all) struct GuestAddr {
  addr : UInt64
}

///|
#derive(Eq, Debug)
pub(all) struct ResolvedTarget {
  loaded_dll : String
  forwarded_from : String?
  symbol : String
  module_base : GuestAddr
  resolved_addr : GuestAddr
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
pub(all) enum GuardPhase {
  Fresh
  InProgress
  Delegated
  Committed
  FailedPreCommit
  FailedPostCommit
}

///|
#derive(Eq, Debug)
pub(all) enum DispatchResult {
  Handled(Win64Regs)
  Delegatable(String)
  FailedPreCommit(String)
  FailedPostCommit(String)
  RejectedReentry(String)
}

///|
pub fn DispatchResult::to_string(self : DispatchResult) -> String {
  match self {
    Handled(_) => "Handled"
    Delegatable(r) => "Delegatable(" + r + ")"
    FailedPreCommit(r) => "FailedPreCommit(" + r + ")"
    FailedPostCommit(r) => "FailedPostCommit(" + r + ")"
    RejectedReentry(r) => "RejectedReentry(" + r + ")"
  }
}

///|
pub struct CallGuard {
  id : UInt64
  thread_id : UInt32
  mut phase : GuardPhase
  mut guest_reexec_blocked : Bool
}

///|
pub fn CallGuard::new(id : UInt64, thread_id : UInt32) -> CallGuard {
  { id, thread_id, phase: Fresh, guest_reexec_blocked: false, }
}

///|
pub fn CallGuard::phase(self : CallGuard) -> GuardPhase {
  self.phase
}

///|
pub fn CallGuard::is_committed(self : CallGuard) -> Bool {
  self.phase == Committed
}

///|
pub fn CallGuard::is_reexec_blocked(self : CallGuard) -> Bool {
  self.guest_reexec_blocked
}

///|
/// Marks the guard as entered for a single invocation.
/// Any already-entered, delegated, committed, or failed guard is rejected
/// immediately as `RejectedReentry` and never falls back to the guest.
pub fn CallGuard::begin(self : CallGuard) -> DispatchResult? {
  match self.phase {
    Fresh => {
      self.phase = InProgress
      None
    }
    InProgress => Some(RejectedReentry("reentrant_call_on_active_guard"))
    Committed => Some(RejectedReentry("already_committed_no_double_exec"))
    Delegated => Some(RejectedReentry("already_delegated_guard_reused"))
    FailedPreCommit => Some(RejectedReentry("failed_pre_commit_guard_reused"))
    FailedPostCommit => Some(RejectedReentry("failed_post_commit_guard_reused"))
  }
}

///|
/// Single owner of the commit + return-register write transition.
/// Once committed, `guest_reexec_blocked` is permanently true for this guard.
fn CallGuard::commit_and_return(
  self : CallGuard,
  regs : Win64Regs,
  eax_value : Int32,
) -> DispatchResult {
  match self.phase {
    InProgress => {
      let next : Win64Regs = { ..regs, rax: ret_i32(eax_value), }
      self.phase = Committed
      self.guest_reexec_blocked = true
      Handled(next)
    }
    _ => RejectedReentry("commit_requires_in_progress_guard")
  }
}

///|
/// Records an exception/fault raised after a call was already committed.
/// Transitions to `FailedPostCommit` while keeping `guest_reexec_blocked = true`
/// so callers MUST halt and execute the original guest API zero times.
pub fn CallGuard::report_post_commit_fault(
  self : CallGuard,
  reason : String,
) -> DispatchResult {
  match self.phase {
    Committed | FailedPostCommit => {
      self.phase = FailedPostCommit
      self.guest_reexec_blocked = true
      FailedPostCommit(reason)
    }
    InProgress => {
      self.phase = FailedPreCommit
      FailedPreCommit(reason)
    }
    _ => RejectedReentry("post_commit_fault_on_uncommitted_guard")
  }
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
fn is_muldiv_target(target : ResolvedTarget) -> Bool {
  if target.symbol != "MulDiv" {
    return false
  }
  let dll_lower = target.loaded_dll.to_lower()
  if dll_lower == "kernel32.dll" || dll_lower == "kernelbase.dll" {
    return true
  }
  match target.forwarded_from {
    Some(origin) => {
      let origin_lower = origin.to_lower()
      origin_lower == "kernel32.dll" || origin_lower == "kernelbase.dll"
    }
    None => false
  }
}

///|
/// Dispatches an opt-in Win64 API call against a resolved loaded-module target.
/// Only `kernel32!MulDiv` (including `kernelbase.dll` forwarding) is enabled for
/// runtime dispatch; stateful APIs (`GetTickCount`, `GetTickCount64`,
/// `GetLastError`, `SetLastError`) return `Delegatable` before any side effect.
pub fn dispatch_win64(
  target : ResolvedTarget,
  regs : Win64Regs,
  guard_state : CallGuard,
  errors : @state.ThreadErrorTable,
) -> DispatchResult {
  match guard_state.begin() {
    Some(rejection) => return rejection
    None => ()
  }
  if regs.return_addr.addr == 0UL {
    guard_state.phase = FailedPreCommit
    return FailedPreCommit("invalid_return_address")
  }
  if (regs.rsp & 0xFUL) != 8UL {
    guard_state.phase = FailedPreCommit
    return FailedPreCommit("misaligned_win64_entry_rsp")
  }
  if target.module_base.addr == 0UL ||
    target.resolved_addr.addr < target.module_base.addr {
    guard_state.phase = FailedPreCommit
    return FailedPreCommit("invalid_aslr_target_address")
  }
  if is_muldiv_target(target) {
    let last_err_before = errors.get_last_error(guard_state.thread_id)
    let a = arg_i32(regs.rcx)
    let b = arg_i32(regs.rdx)
    let c = arg_i32(regs.r8)
    let out = @core.mul_div(a, b, c)
    // Pure MulDiv must never modify the calling thread's LastError.
    if errors.get_last_error(guard_state.thread_id) != last_err_before {
      guard_state.phase = FailedPreCommit
      return FailedPreCommit("lasterror_clobbered")
    }
    return guard_state.commit_and_return(regs, out)
  }
  guard_state.phase = Delegated
  Delegatable("unsupported_or_disabled_api")
}
