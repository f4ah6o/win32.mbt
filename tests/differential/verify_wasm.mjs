import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const wasmPath = process.argv[2];
const oraclePath = process.argv[3];
if (!wasmPath || !oraclePath) {
  console.error("Usage: node verify_wasm.mjs <wasm-path> <oracle-tsv>");
  process.exit(2);
}

const bytes = readFileSync(wasmPath);
const mod = await WebAssembly.compile(bytes);
const imports = WebAssembly.Module.imports(mod);
assert.equal(imports.length, 0, `Expected zero Wasm imports, got: ${JSON.stringify(imports)}`);

const { instance } = await WebAssembly.instantiate(mod, {});
const exp = instance.exports;
assert.equal(typeof exp.win32_mul_div, "function");
assert.equal(typeof exp.win32_tick_reset, "function");
assert.equal(typeof exp.win32_tick_advance, "function");
assert.equal(typeof exp.win32_get_tick_count, "function");
assert.equal(typeof exp.win32_get_tick_count64, "function");

// Verify monotonic clock wrap-around across Wasm boundary
exp.win32_tick_reset(0xFFFFFFF0n);
assert.equal(exp.win32_get_tick_count() >>> 0, 0xFFFFFFF0);
assert.equal(exp.win32_get_tick_count64(), 0xFFFFFFF0n);
exp.win32_tick_advance(0x20n);
assert.equal(exp.win32_get_tick_count() >>> 0, 0x00000010);
assert.equal(exp.win32_get_tick_count64(), 0x100000010n);

// Compare every single vector from MoonBit native oracle against MoonBit Wasm
const lines = readFileSync(oraclePath, "utf8").trim().split(/\r?\n/);
let count = 0;
for (const line of lines) {
  const [tag, aStr, bStr, cStr, expectedStr] = line.split("\t");
  const a = Number(aStr) | 0;
  const b = Number(bStr) | 0;
  const c = Number(cStr) | 0;
  const expected = Number(expectedStr) | 0;
  const actual = exp.win32_mul_div(a, b, c) | 0;
  if (actual !== expected) {
    console.error(`WASM MISMATCH [${tag}] MulDiv(${a}, ${b}, ${c}): native=${expected}, wasm=${actual}`);
    process.exit(1);
  }
  count++;
}
console.log(`PASS: MoonBit Wasm matched MoonBit native on all ${count} vectors with 0 Wasm imports.`);
