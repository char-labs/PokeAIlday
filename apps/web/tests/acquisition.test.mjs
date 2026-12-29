import assert from "node:assert/strict";
import test from "node:test";
import { acquisitionChannel } from "../src/app/acquisition.ts";

test("classifies referrers without returning paths, search terms or hosts", () => {
  for (const [referrer, expected] of [
    ["https://github.com/example?x=1", "github"],
    ["https://www.google.co.kr/search?q=private", "search"],
    ["https://search.naver.com/search.naver?query=test", "search"],
    ["https://github.com.other.example/", "other"],
    ["https://notgoogle.com/", "other"],
    ["https://pokeailday.com/en/", "direct_or_unknown"],
    ["", "direct_or_unknown"],
    ["invalid", "direct_or_unknown"],
  ]) assert.equal(acquisitionChannel(referrer, "pokeailday.com"), expected);
});
