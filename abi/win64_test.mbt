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
fn sample_target(
  loaded_dll : String,
  symbol : String,
  forwarded_from~ : String? = None,
) -> ResolvedTarget {
  {
    loaded_dll,
    forwarded_from,
    symbol,
    module_base: { addr: 0x0000_7FFB_1000_0000UL, },
    resolved_addr: { addr: 0x0000_7FFB_1001_2340UL, },
  }
}

///|
test "dispatch_win64 executes kernel32!MulDiv and preserves nonvolatile registers and LastError" {
  let regs = sample_regs(
    0xFFFF_FFFF_0000_0003UL, 0xABCD_0000_0000_0005UL, 0x1234_0000_0000_0002UL,
  )
  let errors = @state.ThreadErrorTable::new()
  errors.set_last_error(101U, 0x12345U)
  let g = CallGuard::new(1UL, 101U)
  match
    dispatch_win64(sample_target("kernel32.dll", "MulDiv"), regs, g, errors) {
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
      assert_eq(out.return_addr, regs.return_addr)
      assert_eq(g.is_committed(), true)
      assert_eq(g.is_reexec_blocked(), true)
      assert_eq(errors.get_last_error(101U), 0x12345U)
    }
    other => fail("expected Handled, got: " + other.to_string())
  }
}

///|
test "dispatch_win64 zero-extends negative EAX result into RAX without clobbering upper bits" {
  let regs = sample_regs(10UL, 20UL, 0UL) // division by zero -> -1
  let errors = @state.ThreadErrorTable::new()
  let g = CallGuard::new(2UL, 1U)
  match
    dispatch_win64(sample_target("kernel32.dll", "MulDiv"), regs, g, errors) {
    Handled(out) => assert_eq(out.rax, 0x0000_0000_FFFF_FFFFUL)
    other => fail("expected Handled(-1), got: " + other.to_string())
  }
}

///|
test "committed CallGuard never returns Delegatable on double call and fresh guard succeeds" {
  let regs = sample_regs(10UL, 20UL, 3UL)
  let errors = @state.ThreadErrorTable::new()
  let g1 = CallGuard::new(10UL, 1U)
  let first = dispatch_win64(
    sample_target("kernel32.dll", "MulDiv"),
    regs,
    g1,
    errors,
  )
  match first {
    Handled(out) => assert_eq(out.rax, 67UL)
    other => fail("first call should succeed, got: " + other.to_string())
  }
  // Regression test for Round 1 bug: already-committed guard MUST return RejectedReentry, never Delegatable
  let second = dispatch_win64(
    sample_target("kernel32.dll", "MulDiv"),
    regs,
    g1,
    errors,
  )
  assert_eq(second, RejectedReentry("already_committed_no_double_exec"))

  // Legitimate next call allocates a fresh CallGuard and succeeds
  let g2 = CallGuard::new(11UL, 1U)
  match
    dispatch_win64(sample_target("kernel32.dll", "MulDiv"), regs, g2, errors) {
    Handled(out) => assert_eq(out.rax, 67UL)
    other => fail("fresh guard call should succeed, got: " + other.to_string())
  }
}

///|
test "re-entry on active InProgress guard is rejected and never delegates" {
  let regs = sample_regs(3UL, 5UL, 2UL)
  let errors = @state.ThreadErrorTable::new()
  let g = CallGuard::new(20UL, 7U)
  assert_eq(g.begin(), None)
  assert_eq(g.phase(), InProgress)
  let reentrant = dispatch_win64(
    sample_target("kernel32.dll", "MulDiv"),
    regs,
    g,
    errors,
  )
  assert_eq(reentrant, RejectedReentry("reentrant_call_on_active_guard"))
}

///|
test "post-commit fault halts with FailedPostCommit and blocks guest re-execution" {
  let regs = sample_regs(3UL, 5UL, 2UL)
  let errors = @state.ThreadErrorTable::new()
  let g = CallGuard::new(30UL, 9U)
  let mut guest_reexec_count = 0
  let res = dispatch_win64(
    sample_target("kernel32.dll", "MulDiv"),
    regs,
    g,
    errors,
  )
  match res {
    Handled(_) => {
      // Inject fault after commit
      let fault = g.report_post_commit_fault("injected_post_commit_exception")
      assert_eq(fault, FailedPostCommit("injected_post_commit_exception"))
      assert_eq(g.phase(), FailedPostCommit)
      assert_eq(g.is_reexec_blocked(), true)
      if !g.is_reexec_blocked() {
        guest_reexec_count = guest_reexec_count + 1
      }
    }
    other =>
      fail("expected Handled before fault injection, got: " + other.to_string())
  }
  assert_eq(guest_reexec_count, 0)
  // Retrying the faulted guard must also be rejected, never Delegatable
  assert_eq(
    dispatch_win64(sample_target("kernel32.dll", "MulDiv"), regs, g, errors),
    RejectedReentry("failed_post_commit_guard_reused"),
  )
}

///|
test "different threads maintain independent guards and LastError values" {
  let errors = @state.ThreadErrorTable::new()
  errors.set_last_error(1U, 0xAAAAU)
  errors.set_last_error(2U, 0xBBBBU)

  let g_t1 = CallGuard::new(40UL, 1U)
  let g_t2 = CallGuard::new(41UL, 2U)

  match
    dispatch_win64(
      sample_target("kernel32.dll", "MulDiv"),
      sample_regs(6UL, 7UL, 2UL),
      g_t1,
      errors,
    ) {
    Handled(out) => assert_eq(out.rax, 21UL)
    other => fail("thread 1 should succeed, got: " + other.to_string())
  }
  match
    dispatch_win64(
      sample_target(
        "kernelbase.dll",
        "MulDiv",
        forwarded_from=Some("kernel32.dll"),
      ),
      sample_regs(9UL, 5UL, 2UL),
      g_t2,
      errors,
    ) {
    Handled(out) => assert_eq(out.rax, 23UL)
    other => fail("thread 2 should succeed, got: " + other.to_string())
  }
  assert_eq(errors.get_last_error(1U), 0xAAAAU)
  assert_eq(errors.get_last_error(2U), 0xBBBBU)
}

///|
test "dispatch_win64 returns Delegatable before side effects on disabled stateful or unimplemented APIs" {
  let regs = sample_regs(0UL, 0UL, 0UL)
  let errors = @state.ThreadErrorTable::new()
  let apis = [
    "GetLastError", "SetLastError", "GetTickCount", "GetTickCount64", "CreateFileW",
  ]
  for i = 0; i < apis.length(); i = i + 1 {
    let g = CallGuard::new(100UL + i.to_uint64(), 1U)
    assert_eq(
      dispatch_win64(sample_target("kernel32.dll", apis[i]), regs, g, errors),
      Delegatable("unsupported_or_disabled_api"),
    )
    assert_eq(g.phase(), Delegated)
    assert_eq(g.is_committed(), false)
    assert_eq(g.is_reexec_blocked(), false)
  }
}

///|
test "dispatch_win64 rejects misaligned Win64 entry RSP, null return address, and invalid ASLR address" {
  let errors = @state.ThreadErrorTable::new()
  let bad_rsp = { ..sample_regs(1UL, 2UL, 3UL), rsp: 0x0000_7FFF_0000_1000UL, }
  let g1 = CallGuard::new(200UL, 1U)
  assert_eq(
    dispatch_win64(sample_target("kernel32.dll", "MulDiv"), bad_rsp, g1, errors),
    FailedPreCommit("misaligned_win64_entry_rsp"),
  )
  let bad_ret = { ..sample_regs(1UL, 2UL, 3UL), return_addr: { addr: 0UL, }, }
  let g2 = CallGuard::new(201UL, 1U)
  assert_eq(
    dispatch_win64(sample_target("kernel32.dll", "MulDiv"), bad_ret, g2, errors),
    FailedPreCommit("invalid_return_address"),
  )
  let bad_aslr : ResolvedTarget = {
    loaded_dll: "kernel32.dll",
    forwarded_from: None,
    symbol: "MulDiv",
    module_base: { addr: 0x0000_7FFB_2000_0000UL, },
    resolved_addr: { addr: 0x0000_7FFB_1000_0000UL, },
  }
  let g3 = CallGuard::new(202UL, 1U)
  assert_eq(
    dispatch_win64(bad_aslr, sample_regs(1UL, 2UL, 3UL), g3, errors),
    FailedPreCommit("invalid_aslr_target_address"),
  )
}

///|
test "dispatch_win64 matches DLL names and forwarded exports case-insensitively" {
  let regs = sample_regs(3UL, 5UL, 2UL)
  let errors = @state.ThreadErrorTable::new()
  let g1 = CallGuard::new(300UL, 1U)
  match
    dispatch_win64(sample_target("KERNEL32.DLL", "MulDiv"), regs, g1, errors) {
    Handled(out) => assert_eq(out.rax, 8UL)
    other => fail("expected KERNEL32.DLL match, got: " + other.to_string())
  }
  let g2 = CallGuard::new(301UL, 1U)
  match
    dispatch_win64(
      sample_target(
        "KernelBase.dll",
        "MulDiv",
        forwarded_from=Some("KERNEL32.DLL"),
      ),
      regs,
      g2,
      errors,
    ) {
    Handled(out) => assert_eq(out.rax, 8UL)
    other => fail("expected KernelBase.dll match, got: " + other.to_string())
  }
}
