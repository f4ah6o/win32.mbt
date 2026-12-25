///|
/// Pure MoonBit differential test vector generator and oracle.
/// Generates the exact same boundary cases and 10,000 fixed-seed Xorshift64*
/// random cases as the Windows / Wine C harness so all 4 implementations
/// (Windows kernel32.dll, Wine, MoonBit native, MoonBit Wasm) can be compared
/// case-by-case without any Python scripts.

///|
fn xorshift64(state : UInt64) -> UInt64 {
  let mut x = state
  x = x ^ (x >> 12)
  x = x ^ (x << 25)
  x = x ^ (x >> 27)
  x
}

///|
fn next_i32(state : UInt64) -> (UInt64, Int32) {
  let s = xorshift64(state)
  let mixed = s * 0x2545_F491_4F6C_DD1DUL
  let val = (mixed >> 32).to_uint().reinterpret_as_int()
  (s, val)
}

///|
fn emit_case(tag : String, a : Int32, b : Int32, c : Int32) -> Unit {
  let r = @core.mul_div(a, b, c)
  println(
    tag +
    "\t" +
    a.to_string() +
    "\t" +
    b.to_string() +
    "\t" +
    c.to_string() +
    "\t" +
    r.to_string(),
  )
}

///|
fn main {
  let boundaries : Array[Int32] = [
    0, 1, -1, 2, -2, 3, -3, 7, -7, 100, -100, 65535, -65536, 1000000, -1000000, 2147483646,
    2147483647, -2147483647, -2147483648,
  ]
  let edge_vals : Array[Int32] = [
    0, 1, -1, 2, -2, 3, -3, 2147483647, -2147483647, -2147483648,
  ]
  for i = 0; i < edge_vals.length(); i = i + 1 {
    for j = 0; j < edge_vals.length(); j = j + 1 {
      for k = 0; k < edge_vals.length(); k = k + 1 {
        emit_case("edge", edge_vals[i], edge_vals[j], edge_vals[k])
      }
    }
  }
  for i = 0; i < boundaries.length(); i = i + 1 {
    emit_case("b1", boundaries[i], 1, 2)
    emit_case("b2", boundaries[i], -1, 2)
    emit_case("b3", boundaries[i], 2147483647, 2147483647)
    emit_case("b4", boundaries[i], -2147483648, -2147483648)
  }
  let mut rng : UInt64 = 0x5EED_C0DE_2026_1226UL
  for i = 0; i < 10000; i = i + 1 {
    let (s1, a) = next_i32(rng)
    let (s2, b) = next_i32(s1)
    let (s3, c) = next_i32(s2)
    rng = s3
    emit_case("rand", a, b, c)
  }
}
