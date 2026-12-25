///|
fn sample_regs(rcx : UInt64, rdx : UInt64, r8 : UInt64) -> Win64Regs {
  {
    rax: 0xDEAD_BEEF_CAFE_BABEUL,
    rcx,
    rdx,
    r8,
    r9: 0UL,
    rbx: 0x1111UL,
    rbp: 0x2222UL,
    rdi: 0x3333UL,
    rsi: 0x4444UL,
    rsp: 0x0000_7FFF_0000_1008UL,
    r12: 0x5555UL,
    r13: 0x6666UL,
    r14: 0x7777UL,
    r15: 0x8888UL,
    return_addr: { addr: 0x0000_0001_4000_1234UL, },
  }
}

///|
test "dispatch_win64 executes kernel32!MulDiv and preserves all nonvolatile registers" {
  let regs = sample_regs(
    0xFFFF_FFFF_0000_0003UL, 0xABCD_0000_0000_0005UL, 0x1234_0000_0000_0002UL,
  )
  let g = CallGuard::new()
  match dispatch_win64("kernel32.dll", "MulDiv", regs, g) {
    Handled(out) => {
      assert_eq(out.rax, 8UL)
      assert_eq(out.rbx, regs.rbx)
      assert_eq(out.rbp, regs.rbp)
      assert_eq(out.rdi, regs.rdi)
      assert_eq(out.rsi, regs.rsi)
      assert_eq(out.rsp, regs.rsp)
      assert_eq(out.r12, regs.r12)
      assert_eq(out.r13, regs.r13)
      assert_eq(out.r14, regs.r14)
      assert_eq(out.r15, regs.r15)
      assert_eq(g.is_committed(), true)
    }
    FallbackToGuest(reason) => fail("unexpected fallback: " + reason)
  }
}

///|
test "dispatch_win64 prevents double execution after commit" {
  let regs = sample_regs(10UL, 20UL, 3UL)
  let g = CallGuard::new()
  let first = dispatch_win64("kernel32.dll", "MulDiv", regs, g)
  match first {
    Handled(_) => ()
    FallbackToGuest(_) => fail("first call should succeed")
  }
  let second = dispatch_win64("kernel32.dll", "MulDiv", regs, g)
  assert_eq(second, FallbackToGuest("already_committed_no_double_exec"))
}

///|
test "dispatch_win64 falls back before side effects on unimplemented or disabled APIs" {
  let regs = sample_regs(0UL, 0UL, 0UL)
  let g = CallGuard::new()
  assert_eq(
    dispatch_win64("kernel32.dll", "GetLastError", regs, g),
    FallbackToGuest("unsupported_or_disabled_api"),
  )
  assert_eq(
    dispatch_win64("kernel32.dll", "GetTickCount", regs, g),
    FallbackToGuest("unsupported_or_disabled_api"),
  )
  assert_eq(
    dispatch_win64("kernel32.dll", "CreateFileW", regs, g),
    FallbackToGuest("unsupported_or_disabled_api"),
  )
  assert_eq(g.is_committed(), false)
}

///|
test "dispatch_win64 rejects misaligned Win64 entry RSP or null return address" {
  let bad_rsp = { ..sample_regs(1UL, 2UL, 3UL), rsp: 0x0000_7FFF_0000_1000UL, }
  let g1 = CallGuard::new()
  assert_eq(
    dispatch_win64("kernel32.dll", "MulDiv", bad_rsp, g1),
    FallbackToGuest("misaligned_win64_entry_rsp"),
  )
  let bad_ret = { ..sample_regs(1UL, 2UL, 3UL), return_addr: { addr: 0UL, }, }
  let g2 = CallGuard::new()
  assert_eq(
    dispatch_win64("kernel32.dll", "MulDiv", bad_ret, g2),
    FallbackToGuest("invalid_return_address"),
  )
}

///|
test "dispatch_win64 matches DLL names case-insensitively" {
  let regs = sample_regs(3UL, 5UL, 2UL)
  let g1 = CallGuard::new()
  match dispatch_win64("KERNEL32.DLL", "MulDiv", regs, g1) {
    Handled(out) => assert_eq(out.rax, 8UL)
    FallbackToGuest(reason) => fail("expected KERNEL32.DLL match: " + reason)
  }
  let g2 = CallGuard::new()
  match dispatch_win64("KernelBase.dll", "MulDiv", regs, g2) {
    Handled(out) => assert_eq(out.rax, 8UL)
    FallbackToGuest(reason) => fail("expected KernelBase.dll match: " + reason)
  }
}
