import assert from "node:assert/strict";
import test from "node:test";
import {
  alignments,
  isLogin,
  petMarkup,
  templates,
} from "../src/app/pet-template.ts";

test("all layouts preserve the local GIF path without overwriting Mac ownership comments", () => {
  for (const alignment of alignments) {
    for (const template of templates) {
      const snippet = petMarkup(
        { template, alignment },
        "Pet",
        "@test",
        "3W 1L",
      );
      assert.ok(snippet.startsWith(`<div align="${alignment}">`));
      assert.match(snippet, /src="\.\/pokeailday-pet\.gif"/);
      assert.doesNotMatch(snippet, /<!--|pokeailday-pet:/);
      assert.equal(snippet.includes("3W 1L"), template === "trainer");
      assert.equal(snippet.includes("@test"), template === "trainer");
    }
  }
});

test("trainer card defaults to no record, escapes markup and rejects unknown layouts", () => {
  const layout = { template: "trainer", alignment: "center" };
  const snippet = petMarkup(layout, 'A "pet"', "<b>name</b>");
  assert.doesNotMatch(snippet, /<sub>|<b>/);
  assert.match(snippet, /&quot;pet&quot;/);
  assert.throws(() =>
    petMarkup({ ...layout, alignment: 'center" onclick="x' }, "Pet"),
  );
  assert.throws(() => petMarkup({ ...layout, template: "__proto__" }, "Pet"));
});

test("only GitHub user names can be interpolated into preview and repository URLs", () => {
  assert.equal(isLogin("abc-123"), true);
  for (const name of [
    "a/other",
    "a--b",
    "-a",
    "a-",
    "@a",
    "",
    "a".repeat(40),
    null,
  ]) {
    assert.equal(isLogin(name), false);
  }
});
