// Valida o gerador TOTP com os vetores oficiais da RFC 6238 (SHA-1, 8 dígitos) — apêndice B.
import test from "node:test";
import assert from "node:assert/strict";
import { base32Decode, totp } from "../../scripts/lib/totp.mjs";

const key = Buffer.from("12345678901234567890", "ascii");
const vectors = [
  [59, "94287082"], [1111111109, "07081804"], [1111111111, "14050471"],
  [1234567890, "89005924"], [2000000000, "69279037"], [20000000000, "65353130"],
];
for (const [t, expected] of vectors) {
  test(`RFC 6238: T=${t} -> ${expected}`, () => assert.equal(totp(key, t, { digits: 8 }), expected));
}
test("base32 decodifica o segredo padrão de teste", () => {
  assert.equal(base32Decode("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ").toString("ascii"), "12345678901234567890");
});
test("código de 6 dígitos mantém zeros à esquerda", () => assert.match(totp(key, 59), /^\d{6}$/));
