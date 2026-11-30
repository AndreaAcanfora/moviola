"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const zlib = require("node:zlib");
const { Model, highlight, decodeTrace, parseQuery } = require("../../lib/moviola/viewer/model.js");

// Shaped like a recording of test/fixtures/shop.rb: total -> block -> price,
// where the second price call raises KeyError.
function trace() {
  const ev = (type, line, frame, depth, locals, value) => ({ type, file: 0, line, frame, depth, locals, value });
  return {
    format: "moviola/1",
    error: { class: "KeyError", message: "key not found: \"kiwi\"", backtrace: [] },
    files: [{ path: "shop.rb", source: "" }],
    frames: [
      { id: 0, parent: null, label: "Shop#total", file: 0, line: 10 },
      { id: 1, parent: 0, label: "block in Shop#total", file: 0, line: 12 },
      { id: 2, parent: 1, label: "Shop#price", file: 0, line: 18 },
      { id: 3, parent: 0, label: "block in Shop#total", file: 0, line: 12 },
      { id: 4, parent: 3, label: "Shop#price", file: 0, line: 18 }
    ],
    events: [
      ev("call", 10, 0, 1, { items: "[\"apple\", \"kiwi\"]", sum: "nil" }), // 0
      ev("line", 11, 0, 1, { items: "[\"apple\", \"kiwi\"]", sum: "nil" }), // 1
      ev("line", 12, 0, 1, { items: "[\"apple\", \"kiwi\"]", sum: "0" }),   // 2
      ev("call", 12, 1, 2, { item: "\"apple\"" }),                         // 3
      ev("line", 13, 1, 2, { item: "\"apple\"" }),                         // 4
      ev("call", 18, 2, 3, { item: "\"apple\"" }),                         // 5
      ev("line", 19, 2, 3, { item: "\"apple\"" }),                         // 6
      ev("return", 20, 2, 3, { item: "\"apple\"" }, "3"),                  // 7
      ev("return", 14, 1, 2, { item: "\"apple\"" }, "3"),                  // 8
      ev("call", 12, 3, 2, { item: "\"kiwi\"" }),                          // 9
      ev("line", 13, 3, 2, { item: "\"kiwi\"" }),                          // 10
      ev("call", 18, 4, 3, { item: "\"kiwi\"" }),                          // 11
      ev("line", 19, 4, 3, { item: "\"kiwi\"" }),                          // 12
      ev("raise", 19, 4, 3, undefined, "KeyError: key not found: \"kiwi\""), // 13
      ev("return", 20, 4, 3, { item: "\"kiwi\"" }),                        // 14
      ev("return", 14, 3, 2, { item: "\"kiwi\"" }),                        // 15
      ev("return", 16, 0, 1, { items: "[\"apple\", \"kiwi\"]", sum: "3" }) // 16
    ]
  };
}

test("next and prev stay inside the recording", () => {
  const m = new Model(trace());
  assert.equal(m.next(3), 4);
  assert.equal(m.prev(0), 0);
  assert.equal(m.next(16), 16);
  assert.equal(m.last(), 16);
});

test("step over skips the calls made from the current line", () => {
  const m = new Model(trace());
  assert.equal(m.stepOver(2), 16); // the whole each loop runs inside blocks
  assert.equal(m.stepOver(4), 8);  // price(item) -> back in the block
  assert.equal(m.stepOver(5), 6);  // a call event steps to the method's first line
});

test("back over is the mirror of step over", () => {
  const m = new Model(trace());
  assert.equal(m.backOver(16), 2);
  assert.equal(m.backOver(8), 4);
  assert.equal(m.backOver(0), 0);
});

test("step out lands in the caller", () => {
  const m = new Model(trace());
  assert.equal(m.stepOut(6), 8);
  assert.equal(m.stepOut(12), 15);
  assert.equal(m.stepOut(16), 16);
});

test("back out goes to the line that made the call", () => {
  const m = new Model(trace());
  assert.equal(m.backOut(12), 10);
  assert.equal(m.backOut(10), 2);
  assert.equal(m.backOut(1), 0);
});

test("finds the next and previous run of a line", () => {
  const m = new Model(trace());
  assert.equal(m.findLine(0, 0, 13, 1), 4);
  assert.equal(m.findLine(4, 0, 13, 1), 10);
  assert.equal(m.findLine(10, 0, 13, 1), -1);
  assert.equal(m.findLine(10, 0, 13, -1), 4);
});

test("errorIndex points at the final raise", () => {
  const m = new Model(trace());
  assert.equal(m.errorIndex(), 13);
  const ok = trace();
  ok.error = null;
  assert.equal(new Model(ok).errorIndex(), -1);
});

test("locals are marked new, changed, unset or same", () => {
  const m = new Model(trace());
  const status = (i) => Object.fromEntries(m.locals(i).map((l) => [l.name, l.status]));
  assert.deepEqual(status(0), { items: "new", sum: "unset" });
  assert.deepEqual(status(1), { items: "same", sum: "unset" });
  assert.deepEqual(status(2), { items: "same", sum: "changed" });
  assert.deepEqual(status(16), { items: "same", sum: "changed" });
});

test("findValue finds when a variable took a value", () => {
  const m = new Model(trace());
  assert.equal(m.findValue(0, "sum", null, 1), 2);   // the nil before the assignment does not count
  assert.equal(m.findValue(2, "sum", null, 1), 16);
  assert.equal(m.findValue(16, "sum", null, 1), -1);
  assert.equal(m.findValue(0, "sum", "3", 1), 16);
  assert.equal(m.findValue(0, "item", "kiwi", 1), 9);  // the block's argument
  assert.equal(m.findValue(9, "item", "kiwi", 1), -1); // passed on to price: same value, not a new one
  assert.equal(m.findValue(16, "item", "\"apple\"", -1, true), 3);
  assert.equal(m.findValue(16, "item", "apple", -1, true), -1);
  assert.equal(m.findValue(3, "item", null, -1), -1);
  assert.equal(m.findValue(3, "item", null, 1), 9);
  assert.equal(m.findValue(0, "nope", null, 1), -1);
});

test("findValue follows a value into blocks that see the outer locals", () => {
  const t = trace();
  // Two iterations of a block that reads and grows `acc` from the method.
  t.events = [
    { type: "line", file: 0, line: 2, frame: 0, depth: 1, locals: { acc: "[]" } },  // 0
    { type: "call", file: 0, line: 3, frame: 1, depth: 2, locals: { acc: "[]" } },  // 1
    { type: "line", file: 0, line: 4, frame: 1, depth: 2, locals: { acc: "[]" } },  // 2
    { type: "call", file: 0, line: 3, frame: 3, depth: 2, locals: { acc: "[1]" } }, // 3
    { type: "line", file: 0, line: 4, frame: 3, depth: 2, locals: { acc: "[1]" } }, // 4
    { type: "line", file: 0, line: 5, frame: 0, depth: 1, locals: { acc: "[1, 2]" } } // 5
  ];
  const m = new Model(t);
  assert.equal(m.findValue(5, "acc", "[1]", -1, true), 3);
  assert.equal(m.findValue(4, "acc", null, -1), 3);
  assert.equal(m.findValue(4, "acc", "[1]", -1, true), 3);
  assert.equal(m.findValue(3, "acc", "[1]", -1, true), -1);
  assert.equal(m.findValue(6, "acc", "[1, 2]", -1, true), 5);
  assert.equal(m.findValue(6, "acc", "[]", -1, true), 0);
});

test("parseQuery reads a name and an optional value", () => {
  assert.deepEqual(parseQuery("sum"), { name: "sum", value: null });
  assert.deepEqual(parseQuery(" sum = 3 "), { name: "sum", value: "3" });
  assert.deepEqual(parseQuery("item == \"a = b\""), { name: "item", value: "\"a = b\"" });
  assert.deepEqual(parseQuery("sum: nil"), { name: "sum", value: "nil" });
  assert.deepEqual(parseQuery("sum ="), { name: "sum", value: null });
  assert.equal(parseQuery("3 = x"), null);
  assert.equal(parseQuery(""), null);
});

test("a raise shows the locals of the step before it", () => {
  const m = new Model(trace());
  assert.deepEqual(m.locals(13).map((l) => [l.name, l.value]), [["item", "\"kiwi\""]]);
});

test("the call stack walks up to the outermost frame", () => {
  const m = new Model(trace());
  assert.deepEqual(m.stack(12).map((s) => [s.label, s.line, s.event]), [
    ["Shop#price", 19, 12],
    ["block in Shop#total", 13, 10],
    ["Shop#total", 12, 2]
  ]);
});

test("an empty recording does not break navigation", () => {
  const m = new Model({ events: [], frames: [], files: [] });
  assert.equal(m.last(), 0);
  assert.deepEqual(m.stack(0), []);
});

test("highlight marks Ruby tokens and escapes HTML", () => {
  const html = highlight("  def price(item) # <b>");
  assert.match(html, /<span class="tw">def<\/span>/);
  assert.match(html, /<span class="tc"># &lt;b&gt;<\/span>/);
  assert.doesNotMatch(highlight("x = \"</script><img src=x>\""), /<img|<\/script>/);
  assert.match(highlight("@prices.fetch(:a, 10)"), /<span class="tv">@prices<\/span>.*<span class="ty">:a<\/span>.*<span class="tn">10<\/span>/);
  assert.match(highlight("x = 'a # b'"), /<span class="ts">&#39;a # b&#39;<\/span>/);
});

test("decodeTrace reads plain and gzipped recordings", async () => {
  const trace = { format: "moviola/1", events: [{ type: "line", locals: { s: "\"é <\"" } }] };
  const json = JSON.stringify(trace);
  const packed = zlib.gzipSync(json).toString("base64");

  assert.deepEqual(await decodeTrace(json, "json"), trace);
  assert.deepEqual(await decodeTrace(json, null), trace);
  assert.deepEqual(await decodeTrace(packed, "gzip+base64"), trace);
  assert.deepEqual(await decodeTrace(packed.replace(/(.{10})/g, "$1\n"), "gzip+base64"), trace);
  await assert.rejects(decodeTrace(json, "brotli"), /unknown trace encoding/);
  await assert.rejects(decodeTrace("{", "json"));
});
