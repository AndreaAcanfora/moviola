// moviola viewer: navigation over a "moviola/1" trace, with no DOM access so
// it can be tested with Node. Loaded as a plain script in the HTML viewer
// (where it defines window.Moviola) and with require() in the tests.
(function (root) {
  "use strict";

  function Model(trace) {
    this.trace = trace;
    this.events = trace.events || [];
    this.frames = trace.frames || [];
    this.files = trace.files || [];
    this.size = this.events.length;
    this.index();
  }

  // One pass over the events to precompute what navigation needs:
  //   prevInFrame[i] - previous event of the same frame, or -1
  //   firstOfFrame[f] - first event of frame f
  //   callSite[f]     - last event of f's parent before f started, or -1
  Model.prototype.index = function () {
    var n = this.size;
    var last = {};
    this.prevInFrame = new Int32Array(n);
    this.firstOfFrame = {};
    this.callSite = {};
    for (var i = 0; i < n; i++) {
      var f = this.events[i].frame;
      if (!(f in this.firstOfFrame)) {
        this.firstOfFrame[f] = i;
        var frame = this.frames[f];
        var parent = frame ? frame.parent : null;
        this.callSite[f] = parent !== null && parent !== undefined && parent in last ? last[parent] : -1;
      }
      this.prevInFrame[i] = f in last ? last[f] : -1;
      last[f] = i;
    }
  };

  Model.prototype.clamp = function (i) {
    if (this.size === 0) return 0;
    return Math.max(0, Math.min(this.size - 1, i | 0));
  };

  Model.prototype.next = function (i) { return this.clamp(i + 1); };
  Model.prototype.prev = function (i) { return this.clamp(i - 1); };
  Model.prototype.first = function () { return 0; };
  Model.prototype.last = function () { return this.clamp(this.size - 1); };

  // Next step that is not inside a call made from the current one.
  Model.prototype.stepOver = function (i) {
    var d = this.events[i].depth;
    for (var j = i + 1; j < this.size; j++) {
      if (this.events[j].depth <= d) return j;
    }
    return this.last();
  };

  // Previous step that is not inside a call made from the current one.
  Model.prototype.backOver = function (i) {
    var d = this.events[i].depth;
    for (var j = i - 1; j >= 0; j--) {
      if (this.events[j].depth <= d) return j;
    }
    return 0;
  };

  // First step back in the caller after the current frame is left.
  Model.prototype.stepOut = function (i) {
    var d = this.events[i].depth;
    for (var j = i + 1; j < this.size; j++) {
      if (this.events[j].depth < d) return j;
    }
    return this.last();
  };

  // The caller's line that started the current frame.
  Model.prototype.backOut = function (i) {
    var f = this.events[i].frame;
    var site = this.callSite[f];
    if (site >= 0) return site;
    return this.clamp(this.firstOfFrame[f] - 1);
  };

  // Next (dir = 1) or previous (dir = -1) time a line of a file ran.
  Model.prototype.findLine = function (i, file, line, dir) {
    for (var j = i + dir; j >= 0 && j < this.size; j += dir) {
      var e = this.events[j];
      if (e.file === file && e.line === line && e.type !== "return") return j;
    }
    return -1;
  };

  // The raise that ended the recording, or -1 if it finished normally.
  Model.prototype.errorIndex = function () {
    if (!this.trace.error) return -1;
    for (var j = this.size - 1; j >= 0; j--) {
      if (this.events[j].type === "raise") return j;
    }
    return -1;
  };

  // Locals shown at step i. Raise events carry none, so they borrow those of
  // the frame's previous step.
  Model.prototype.localsEvent = function (i) {
    var j = i;
    while (j >= 0 && !this.events[j].locals) j = this.prevInFrame[j];
    return j;
  };

  // [{name, value, status}] where status is
  //   "new"     - first time the variable shows up in this frame
  //   "changed" - value differs from the frame's previous step
  //   "unset"   - nil, and has been nil in every step of the frame so far
  //               (Ruby lists locals assigned further down as nil)
  //   "same"    - none of the above
  Model.prototype.locals = function (i) {
    var j = this.localsEvent(i);
    if (j < 0) return [];
    var now = this.events[j].locals;
    var k = this.localsEvent(this.prevInFrame[j]);
    var before = k >= 0 ? this.events[k].locals : null;
    var self = this;
    return Object.keys(now).map(function (name) {
      var value = now[name];
      var status = "same";
      if (value === "nil" && !self.everSet(j, name)) status = "unset";
      else if (!before || !(name in before)) status = "new";
      else if (before[name] !== value) status = "changed";
      return { name: name, value: value, status: status };
    });
  };

  Model.prototype.everSet = function (i, name) {
    for (var j = i; j >= 0; j = this.prevInFrame[j]) {
      var locals = this.events[j].locals;
      if (locals && name in locals && locals[name] !== "nil") return true;
    }
    return false;
  };

  // Next (dir = 1) or previous (dir = -1) step where local `name` took a
  // new value: one that differs from the last step, in any frame, that had
  // a local with that name. Comparing across frames follows a value into
  // blocks (which see the outer locals) and into the arguments of a call,
  // so the answer is where it was assigned, not where it was passed along.
  // Locals are recorded before each line runs, so that is the step right
  // after the assignment. With `query`, only values containing it count
  // (all of it with `exact`); a nil that was never assigned is skipped.
  // Returns -1 when there is none.
  Model.prototype.findValue = function (i, name, query, dir, exact) {
    var steps = this.stepsWith(name);
    // Position in `steps` of the first step after (or before) i.
    var lo = 0, hi = steps.length;
    while (lo < hi) {
      var mid = (lo + hi) >> 1;
      if (steps[mid] <= i) lo = mid + 1; else hi = mid;
    }
    var p = dir > 0 ? lo : lo - 1;
    if (dir < 0 && p >= 0 && steps[p] === i) p--;
    for (; p >= 0 && p < steps.length; p += dir) {
      var j = steps[p];
      var value = this.events[j].locals[name];
      if (p > 0 && this.events[steps[p - 1]].locals[name] === value) continue;
      if (query !== null && query !== undefined && query !== "") {
        if (exact ? value !== query : value.indexOf(query) < 0) continue;
      }
      if (value === "nil" && !this.everSet(j, name)) continue;
      return j;
    }
    return -1;
  };

  // Steps whose locals include `name`, in order (computed once per name).
  Model.prototype.stepsWith = function (name) {
    this.byName = this.byName || {};
    if (Object.prototype.hasOwnProperty.call(this.byName, name)) return this.byName[name];
    var out = [];
    for (var j = 0; j < this.size; j++) {
      var locals = this.events[j].locals;
      if (locals && Object.prototype.hasOwnProperty.call(locals, name)) out.push(j);
    }
    return (this.byName[name] = out);
  };

  // "sum", "sum = 3", "sum == 3" or "sum: 3" -> { name, value }; value is
  // null when only a name is given. null if it isn't a variable name.
  function parseQuery(text) {
    var m = /^\s*([A-Za-z_][A-Za-z0-9_]*)\s*(?:(?:==?|:)\s*(.*?))?\s*$/.exec(text || "");
    if (!m) return null;
    return { name: m[1], value: m[2] === undefined || m[2] === "" ? null : m[2] };
  }

  // Call stack at step i, innermost first: [{frame, label, file, line, event}].
  // `event` is the step to jump to for that frame (where it was at step i).
  Model.prototype.stack = function (i) {
    var out = [];
    if (this.size === 0) return out;
    var e = this.events[i];
    var f = e.frame;
    var at = i;
    var guard = 0;
    while (f !== null && f !== undefined && this.frames[f] && guard++ < 10000) {
      var frame = this.frames[f];
      var ev = at >= 0 ? this.events[at] : null;
      out.push({ frame: f, label: frame.label, file: ev ? ev.file : frame.file,
                 line: ev ? ev.line : frame.line, event: at });
      at = this.callSite[f];
      if (at === undefined) at = -1;
      f = frame.parent;
    }
    return out;
  };

  // Ruby syntax highlighting, one line at a time. Good enough for reading:
  // heredocs and multi-line strings are not tracked across lines.
  var KEYWORDS = ("BEGIN END alias and begin break case class def defined? do else elsif end ensure " +
    "false for if in module next nil not or redo rescue retry return self super then true undef " +
    "unless until when while yield __FILE__ __LINE__ __method__ raise require require_relative " +
    "attr_reader attr_writer attr_accessor private protected public loop lambda proc").split(" ");
  var KEYWORD = {};
  KEYWORDS.forEach(function (k) { KEYWORD[k] = true; });

  var TOKEN = new RegExp([
    "(#.*$)",                                                // 1 comment
    "(\"(?:[^\"\\\\]|\\\\.)*\"?|'(?:[^'\\\\]|\\\\.)*'?)",    // 2 string
    "(:[A-Za-z_][A-Za-z0-9_]*[?!=]?|[A-Za-z_][A-Za-z0-9_]*:(?!:))", // 3 symbol / label
    "(@@?[A-Za-z_][A-Za-z0-9_]*|\\$[A-Za-z_][A-Za-z0-9_]*)", // 4 instance / global var
    "(\\b\\d[\\d_]*(?:\\.\\d+)?\\b)",                        // 5 number
    "([A-Z][A-Za-z0-9_]*)",                                  // 6 constant
    "([a-z_][A-Za-z0-9_]*[?!]?)"                             // 7 identifier
  ].join("|"), "g");

  var CLASSES = [null, "c", "s", "y", "v", "n", "k"];

  function escapeHTML(text) {
    return text.replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;" }[c];
    });
  }

  function highlight(line) {
    var out = "";
    var pos = 0;
    var m;
    TOKEN.lastIndex = 0;
    while ((m = TOKEN.exec(line)) !== null) {
      if (m[0] === "") { TOKEN.lastIndex++; continue; }
      out += escapeHTML(line.slice(pos, m.index));
      var cls = null;
      for (var g = 1; g <= 6; g++) {
        if (m[g] !== undefined) { cls = CLASSES[g]; break; }
      }
      if (m[7] !== undefined) cls = KEYWORD[m[7]] ? "w" : null;
      var text = escapeHTML(m[0]);
      out += cls ? "<span class=\"t" + cls + "\">" + text + "</span>" : text;
      pos = m.index + m[0].length;
    }
    return out + escapeHTML(line.slice(pos));
  }

  // The recording embedded in the page, as a Promise of the trace object.
  // "gzip+base64" is inflated with DecompressionStream; "json" (or no
  // encoding) is parsed as is.
  function decodeTrace(text, encoding) {
    try {
      if (!encoding || encoding === "json") return Promise.resolve(JSON.parse(text));
      if (encoding !== "gzip+base64") throw new Error("unknown trace encoding: " + encoding);
      if (typeof DecompressionStream === "undefined") {
        throw new Error("this browser cannot inflate the recording (no DecompressionStream)");
      }
      var binary = atob(text.replace(/\s+/g, ""));
      var bytes = new Uint8Array(binary.length);
      for (var i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
      var stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
      return new Response(stream).text().then(JSON.parse);
    } catch (err) {
      return Promise.reject(err);
    }
  }

  var api = { Model: Model, highlight: highlight, escapeHTML: escapeHTML, decodeTrace: decodeTrace,
             parseQuery: parseQuery };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  else root.Moviola = api;
})(this);
