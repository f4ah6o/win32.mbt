#include <stdint.h>
#include <stdio.h>
#include <windows.h>

static uint64_t xorshift64(uint64_t x) {
  x ^= x >> 12;
  x ^= x << 25;
  x ^= x >> 27;
  return x;
}

static int32_t next_i32(uint64_t *state) {
  uint64_t s = xorshift64(*state);
  *state = s;
  uint64_t mixed = s * 0x2545F4914F6CDD1DULL;
  return (int32_t)(uint32_t)(mixed >> 32);
}

static void emit_case(const char *tag, int32_t a, int32_t b, int32_t c) {
  int r = MulDiv(a, b, c);
  printf("%s\t%d\t%d\t%d\t%d\n", tag, a, b, c, r);
}

int main(void) {
  /* Verify LastError preservation across success, zero-div, and overflow */
  SetLastError(0x12345U);
  volatile int r1 = MulDiv(3, 5, 2);
  DWORD e1 = GetLastError();
  SetLastError(0x12345U);
  volatile int r2 = MulDiv(1, 1, 0);
  DWORD e2 = GetLastError();
  SetLastError(0x12345U);
  volatile int r3 = MulDiv(2147483647, 2, 1);
  DWORD e3 = GetLastError();
  fprintf(stderr, "LAST_ERROR_CHECK r=(%d,%d,%d) err=(0x%lx,0x%lx,0x%lx)\n",
          r1, r2, r3, (unsigned long)e1, (unsigned long)e2, (unsigned long)e3);

  /* Check actual export target in kernel32 / kernelbase */
  HMODULE hK32 = GetModuleHandleA("kernel32.dll");
  HMODULE hKB = GetModuleHandleA("kernelbase.dll");
  FARPROC pK32 = hK32 ? GetProcAddress(hK32, "MulDiv") : NULL;
  FARPROC pKB = hKB ? GetProcAddress(hKB, "MulDiv") : NULL;
  fprintf(stderr, "FORWARD_CHECK kernel32=%p kernelbase=%p same=%d\n",
          (void *)pK32, (void *)pKB, (pK32 != NULL && pK32 == pKB) ? 1 : 0);

  /* Verify GetTickCount / GetTickCount64 monotonicity */
  DWORD t32_a = GetTickCount();
  ULONGLONG t64_a = GetTickCount64();
  Sleep(25);
  DWORD t32_b = GetTickCount();
  ULONGLONG t64_b = GetTickCount64();
  fprintf(stderr, "TICK_CHECK t32_delta=%lu t64_delta=%llu\n",
          (unsigned long)(t32_b - t32_a),
          (unsigned long long)(t64_b - t64_a));

  const int32_t boundaries[] = {
    0, 1, -1, 2, -2, 3, -3, 7, -7, 100, -100, 65535, -65536, 1000000, -1000000,
    2147483646, 2147483647, -2147483647, (int32_t)0x80000000U
  };
  const int32_t edge_vals[] = {
    0, 1, -1, 2, -2, 3, -3, 2147483647, -2147483647, (int32_t)0x80000000U
  };
  size_t n_edge = sizeof(edge_vals) / sizeof(edge_vals[0]);
  size_t n_bound = sizeof(boundaries) / sizeof(boundaries[0]);

  for (size_t i = 0; i < n_edge; i++) {
    for (size_t j = 0; j < n_edge; j++) {
      for (size_t k = 0; k < n_edge; k++) {
        emit_case("edge", edge_vals[i], edge_vals[j], edge_vals[k]);
      }
    }
  }
  for (size_t i = 0; i < n_bound; i++) {
    emit_case("b1", boundaries[i], 1, 2);
    emit_case("b2", boundaries[i], -1, 2);
    emit_case("b3", boundaries[i], 2147483647, 2147483647);
    emit_case("b4", boundaries[i], (int32_t)0x80000000U, (int32_t)0x80000000U);
  }

  uint64_t rng = 0x5EEDC0DE20261226ULL;
  for (int i = 0; i < 10000; i++) {
    int32_t a = next_i32(&rng);
    int32_t b = next_i32(&rng);
    int32_t c = next_i32(&rng);
    emit_case("rand", a, b, c);
  }
  return 0;
}
