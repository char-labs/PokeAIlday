// Run: node --test apps/web/tests/device.test.mjs
import assert from "node:assert/strict";
import test from "node:test";
import { readDevice } from "../src/app/device.ts";

const mac = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)";
const windows = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)";
const read = (userAgent, { hints, gpu = "", touch = 0 } = {}) =>
  readDevice(
    {
      userAgent,
      maxTouchPoints: touch,
      userAgentData: hints && { getHighEntropyValues: async () => hints },
    },
    () => gpu,
  );

test("Chromium reports the chip", async () => {
  assert.deepEqual(await read(mac, { hints: { architecture: "arm" } }), { os: "mac", arch: "arm" });
  assert.deepEqual(await read(mac, { hints: { architecture: "x86", bitness: "64" } }), { os: "mac", arch: "x86" });
  assert.deepEqual(await read(windows, { hints: { architecture: "arm", bitness: "64" } }), { os: "windows", arch: "arm" });
  assert.deepEqual(await read(windows, { hints: { architecture: "x86", bitness: "64" } }), { os: "windows", arch: "x86" });
});

test("32-bit Windows gets no 64-bit recommendation, a 32-bit browser on 64-bit Windows does", async () => {
  assert.deepEqual(await read(windows, { hints: { architecture: "x86", bitness: "32", wow64: false } }), { os: "windows" });
  assert.deepEqual(await read(windows, { hints: { architecture: "x86", bitness: "32", wow64: true } }), { os: "windows", arch: "x86" });
});

test("other browsers use the GPU name or stay unknown", async () => {
  assert.deepEqual(await read(mac, { gpu: "Apple M1, or similar" }), { os: "mac", arch: "arm" });
  assert.deepEqual(await read(mac, { gpu: "Intel(R) HD Graphics 400, or similar" }), { os: "mac", arch: "x86" });
  assert.deepEqual(await read(mac, { gpu: "Apple GPU" }), { os: "mac" });
  assert.deepEqual(await read(windows), { os: "windows" });
});

test("a refused hint request keeps the OS", async () => {
  const userAgentData = { getHighEntropyValues: () => Promise.reject(new Error("blocked")) };
  assert.deepEqual(await readDevice({ userAgent: windows, userAgentData }, () => ""), { os: "windows" });
});

test("phones, iPads and Linux are not matched", async () => {
  assert.equal(await read(mac, { touch: 5 }), undefined);
  assert.equal(await read("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)"), undefined);
  assert.equal(await read("Mozilla/5.0 (X11; Linux x86_64)"), undefined);
});
