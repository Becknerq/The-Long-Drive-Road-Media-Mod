"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const script = fs.readFileSync(path.join(__dirname, "..", "hosted-player", "player.js"), "utf8");

function render(hash) {
  let frame = null;
  const document = {
    createElement(tag) {
      assert.equal(tag, "iframe");
      return {};
    },
    getElementById(id) {
      assert.equal(id, "player");
      return { replaceChildren(child) { frame = child; } };
    },
  };
  vm.runInNewContext(script, { document, window: { location: { hash } }, URLSearchParams });
  return frame;
}

test("valid video creates a visible YouTube embed", () => {
  const frame = render("#v=Abc_def-123");
  assert.equal(frame.src, "https://www.youtube.com/embed/Abc_def-123");
  assert.equal(frame.referrerPolicy, "strict-origin-when-cross-origin");
  assert.equal(frame.allowFullscreen, true);
});

test("invalid or ambiguous IDs do not create an embed", () => {
  for (const hash of ["", "#v=short", "#v=Abc_def-123&v=abcdefghijk", "#v=Abc_def-123%2Fmore"]) {
    assert.equal(render(hash), null);
  }
});
