// moviola viewer: draws a recording and wires up the controls. Navigation
// logic lives in model.js; this file only touches the DOM. Every value from
// the recording is inserted as text, never as HTML (the highlighter escapes
// the source itself).
(function () {
  "use strict";

  var Moviola = window.Moviola;
  var source = document.getElementById("moviola-trace");
  Moviola.decodeTrace(source.textContent, source.getAttribute("data-encoding")).then(start).catch(failed);

  function failed(err) {
    if (window.console) console.error(err);
    var p = document.createElement("p");
    p.className = "missing";
    p.textContent = "Could not read the recording: " + (err && err.message ? err.message : err);
    document.getElementById("code").appendChild(p);
  }

  function start(trace) {
    var model = new Moviola.Model(trace);
    var $ = function (id) { return document.getElementById(id); };

    var state = { at: 0, file: -1, timer: null };
    var lineNodes = [];       // DOM nodes of the file on screen, by line - 1
    var ranLines = ranByFile();
    var errorAt = model.errorIndex();

    function ranByFile() {
      var out = {};
      trace.events.forEach(function (e) {
        (out[e.file] = out[e.file] || {})[e.line] = true;
      });
      return out;
    }

    function el(tag, attrs, text) {
      var node = document.createElement(tag);
      if (attrs) Object.keys(attrs).forEach(function (k) { node.setAttribute(k, attrs[k]); });
      if (text !== undefined) node.textContent = text;
      return node;
    }

    function fileName(i) {
      var f = trace.files[i];
      return f ? f.path : "?";
    }

    // --- header ---------------------------------------------------------------

    function renderMeta() {
      var meta = $("meta");
      var status = trace.error ? el("span", { class: "failed" }, "raised " + trace.error["class"])
                               : el("span", { class: "passed" }, trace.result === null ? "finished" : "returned " + trace.result);
      meta.appendChild(status);
      var bits = [count(model.size, "step"), count(trace.frames.length, "frame"), formatDuration(trace.duration), trace.ruby];
      if (trace.truncated) bits.push("truncated at max_events");
      meta.appendChild(document.createTextNode(" · " + bits.filter(Boolean).join(" · ")));
    }

    function count(n, noun) { return n + " " + noun + (n === 1 ? "" : "s"); }

    function formatDuration(s) {
      if (typeof s !== "number") return null;
      return s < 1 ? (s * 1000).toFixed(1) + " ms" : s.toFixed(2) + " s";
    }

    // --- source ---------------------------------------------------------------

    function renderTabs() {
      var nav = $("files");
      trace.files.forEach(function (f, i) {
        var b = el("button", { type: "button", "data-file": i, title: f.path }, f.path.split("/").pop());
        b.addEventListener("click", function () { showFile(i); });
        nav.appendChild(b);
      });
      nav.hidden = trace.files.length < 2;
    }

    function showFile(i) {
      if (state.file === i) return;
      state.file = i;
      var code = $("code");
      code.textContent = "";
      lineNodes = [];
      Array.prototype.forEach.call($("files").children, function (b) {
        b.setAttribute("aria-current", String(Number(b.dataset.file) === i));
      });
      var file = trace.files[i];
      if (!file || file.source === null || file.source === undefined) {
        code.appendChild(el("p", { class: "missing" }, "The source of " + fileName(i) + " was not available when it was recorded."));
        return;
      }
      var ran = ranLines[i] || {};
      var fragment = document.createDocumentFragment();
      file.source.replace(/\n$/, "").split("\n").forEach(function (text, n) {
        var row = el("div", { class: ran[n + 1] ? "ln ran" : "ln" });
        var no = el("span", { class: "no", "data-line": n + 1 }, String(n + 1));
        var tx = el("span", { class: "tx" });
        tx.innerHTML = Moviola.highlight(text); // escaped by highlight()
        row.appendChild(no);
        row.appendChild(tx);
        fragment.appendChild(row);
        lineNodes.push(row);
      });
      code.appendChild(fragment);
    }

    $("code").addEventListener("click", function (ev) {
      var line = ev.target.dataset && ev.target.dataset.line;
      if (!line) return;
      var j = model.findLine(state.at, state.file, Number(line), ev.shiftKey ? -1 : 1);
      if (j >= 0) go(j);
    });

    var marked = null;
    var annotation = null;

    function markLine(e) {
      if (marked) marked.classList.remove("current");
      if (annotation) annotation.remove();
      marked = annotation = null;
      var row = lineNodes[e.line - 1];
      if (!row) return;
      row.classList.add("current");
      marked = row;
      if (e.type === "return" && e.value !== undefined) annotation = el("span", { class: "ann" }, "returns " + e.value);
      if (e.type === "raise") annotation = el("span", { class: "ann raise" }, "raises " + e.value);
      if (annotation) row.appendChild(annotation);
      scrollIntoView(row);
    }

    function scrollIntoView(row) {
      var code = $("code");
      var top = row.offsetTop - code.offsetTop;
      if (top < code.scrollTop + 40 || top > code.scrollTop + code.clientHeight * 0.6) {
        code.scrollTop = top - code.clientHeight / 3;
      }
    }

    // --- side panels ----------------------------------------------------------

    var KIND = { call: "call", line: "line", "return": "return", raise: "raise" };

    function renderStep(e) {
      var box = $("step");
      box.textContent = "";
      var frame = trace.frames[e.frame];
      var head = el("div");
      head.appendChild(el("span", { class: "kind " + e.type }, KIND[e.type] || e.type));
      head.appendChild(document.createTextNode(" " + (frame ? frame.label : "?")));
      box.appendChild(head);
      box.appendChild(el("div", { class: "where" }, fileName(e.file) + ":" + e.line));
      if (frame && frame.receiver) box.appendChild(el("div", { class: "where", title: "self when the frame started" }, "self: " + frame.receiver));
      if (e.type === "return" && e.value !== undefined) box.appendChild(el("div", { class: "value" }, "⇐ " + e.value));
      if (e.type === "return" && e.value === undefined) box.appendChild(el("div", { class: "value" }, "left by the exception"));
      if (e.type === "raise") box.appendChild(el("div", { class: "value" }, e.value));
    }

    function renderLocals(i) {
      var body = $("locals").tBodies[0];
      body.textContent = "";
      var locals = model.locals(i);
      if (locals.length === 0) {
        var row = el("tr");
        row.appendChild(el("td", { class: "empty", colspan: "2" }, "no local variables"));
        body.appendChild(row);
        return;
      }
      locals.forEach(function (l) {
        var row = el("tr", { class: l.status, "data-name": l.name });
        row.title = l.status === "unset" ? "not assigned yet (Ruby lists it as nil)"
                                         : "Click: go to where " + l.name + " took this value";
        row.appendChild(el("td", null, l.name));
        row.appendChild(el("td", null, l.value));
        body.appendChild(row);
      });
    }

    // --- find -----------------------------------------------------------------

    // Clicking a local goes back to the step where it took its current value.
    $("locals").addEventListener("click", function (ev) {
      var row = ev.target.closest ? ev.target.closest("tr[data-name]") : null;
      if (!row || row.classList.contains("unset")) return;
      var name = row.getAttribute("data-name");
      var value = row.cells[1].textContent;
      var j = model.findValue(state.at + 1, name, value, -1, true);
      $("find-input").value = name + " = " + value;
      stop();
      if (j >= 0) go(j);
      var cut = /…$/.test(value) ? " (as far as the shortened value shows)" : "";
      findStatus(j >= 0 ? name + " took this value at step " + (j + 1) + cut : "");
    });

    function find(dir) {
      var q = Moviola.parseQuery($("find-input").value);
      if (!q) return findStatus($("find-input").value.trim() ? "type a variable name, optionally = value" : "");
      var j = model.findValue(state.at, q.name, q.value, dir);
      stop();
      if (j < 0) {
        return findStatus("no " + (dir > 0 ? "later" : "earlier") + " step where " + q.name +
                          (q.value === null ? " changes" : " takes a value containing " + q.value));
      }
      go(j);
      findStatus("step " + (j + 1) + ": " + q.name + " = " + trace.events[j].locals[q.name]);
    }

    function findStatus(text) { $("find-status").textContent = text; }

    $("find").addEventListener("submit", function (ev) { ev.preventDefault(); find(1); });
    $("find").querySelector("[data-find='-1']").addEventListener("click", function () { find(-1); });
    $("find-input").addEventListener("keydown", function (ev) {
      if (ev.key === "Enter" && ev.shiftKey) { ev.preventDefault(); find(-1); }
      if (ev.key === "Escape") { ev.target.blur(); }
    });

    function renderStack(i) {
      var list = $("stack");
      list.textContent = "";
      model.stack(i).forEach(function (s) {
        var item = el("li", { title: "Go to this frame" }, s.label + " ");
        item.appendChild(el("span", null, fileName(s.file) + ":" + s.line));
        if (s.event >= 0) item.addEventListener("click", function () { go(s.event); });
        list.appendChild(item);
      });
    }

    function renderError() {
      if (!trace.error) return;
      $("error").hidden = false;
      $("error-message").textContent = trace.error["class"] + ": " + trace.error.message;
      $("error-jump").hidden = errorAt < 0;
      $("error-jump").addEventListener("click", function () { go(errorAt); });
      (trace.error.backtrace || []).forEach(function (line) {
        $("error-backtrace").appendChild(el("li", null, line));
      });
    }

    // --- timeline -------------------------------------------------------------

    var canvas = $("timeline");
    var raiseIndexes = [];
    trace.events.forEach(function (e, i) { if (e.type === "raise") raiseIndexes.push(i); });

    // Deepest stack in each pixel column, from 0 to 1. Only recomputed when
    // the width changes: going through every step on each move would make
    // stepping through a long recording sluggish.
    var depthCache = { width: 0, columns: [] };
    var maxDepth = 1;
    trace.events.forEach(function (e) { if (e.depth > maxDepth) maxDepth = e.depth; });

    function depthColumns(width) {
      if (depthCache.width === width) return depthCache.columns;
      var per = model.size / width;
      var columns = [];
      for (var x = 0; x < width; x++) {
        var from = Math.floor(x * per);
        var to = Math.max(from + 1, Math.floor((x + 1) * per));
        var depth = 0;
        for (var j = from; j < to && j < model.size; j++) {
          if (trace.events[j].depth > depth) depth = trace.events[j].depth;
        }
        columns.push(depth / maxDepth);
      }
      depthCache = { width: width, columns: columns };
      return columns;
    }

    function drawTimeline() {
      var ratio = window.devicePixelRatio || 1;
      var width = canvas.clientWidth;
      var height = canvas.clientHeight;
      canvas.width = Math.max(1, Math.round(width * ratio));
      canvas.height = Math.max(1, Math.round(height * ratio));
      var ctx = canvas.getContext("2d");
      ctx.scale(ratio, ratio);
      var style = getComputedStyle(document.documentElement);
      if (model.size === 0 || width === 0) return;

      var columns = depthColumns(Math.max(1, Math.floor(width)));
      ctx.fillStyle = style.getPropertyValue("--ran");
      columns.forEach(function (depth, x) {
        var h = Math.max(2, depth * (height - 4));
        ctx.fillRect(x, height - h, 1, h);
      });
      var at = function (i) { return Math.floor((i + 0.5) / model.size * width); };
      ctx.fillStyle = style.getPropertyValue("--error");
      raiseIndexes.forEach(function (i) { ctx.fillRect(at(i) - 1, 0, 2, height); });
      ctx.fillStyle = style.getPropertyValue("--accent");
      ctx.fillRect(at(state.at) - 1, 0, 3, height);
    }

    function seekFromTimeline(ev) {
      var rect = canvas.getBoundingClientRect();
      go(Math.floor((ev.clientX - rect.left) / rect.width * model.size));
    }

    canvas.addEventListener("pointerdown", function (ev) {
      canvas.setPointerCapture(ev.pointerId);
      seekFromTimeline(ev);
    });
    canvas.addEventListener("pointermove", function (ev) {
      if (canvas.hasPointerCapture(ev.pointerId)) seekFromTimeline(ev);
    });

    // --- navigation -----------------------------------------------------------

    function go(i) {
      if (model.size === 0) return;
      state.at = model.clamp(i);
      var e = trace.events[state.at];
      showFile(e.file);
      markLine(e);
      renderStep(e);
      renderLocals(state.at);
      renderStack(state.at);
      $("slider").value = state.at;
      $("position").textContent = "step " + (state.at + 1) + " / " + model.size;
      drawTimeline();
      if (history.replaceState) history.replaceState(null, "", "#" + (state.at + 1));
    }

    var ACTIONS = {
      first: function () { return model.first(); },
      last: function () { return model.last(); },
      next: function (i) { return model.next(i); },
      prev: function (i) { return model.prev(i); },
      stepOver: function (i) { return model.stepOver(i); },
      backOver: function (i) { return model.backOver(i); },
      stepOut: function (i) { return model.stepOut(i); },
      backOut: function (i) { return model.backOut(i); },
      error: function (i) { return errorAt >= 0 ? errorAt : i; }
    };

    function run(action) {
      if (action === "play") return togglePlay();
      stop();
      if (ACTIONS[action] && model.size > 0) go(ACTIONS[action](state.at));
    }

    function togglePlay() {
      if (state.timer) return stop();
      if (state.at >= model.size - 1) go(0);
      $("play").textContent = "⏸";
      state.timer = setInterval(function () {
        if (state.at >= model.size - 1) return stop();
        go(state.at + 1);
      }, 120);
    }

    function stop() {
      if (!state.timer) return;
      clearInterval(state.timer);
      state.timer = null;
      $("play").textContent = "▶";
    }

    var KEYS = {
      ArrowRight: "next", l: "next", ArrowLeft: "prev", h: "prev",
      ArrowDown: "stepOver", n: "stepOver", ArrowUp: "backOver", N: "backOver",
      o: "stepOut", O: "backOut", Home: "first", End: "last", e: "error", E: "error", " ": "play"
    };

    document.addEventListener("keydown", function (ev) {
      if (ev.ctrlKey || ev.metaKey || ev.altKey) return;
      if ($("help").open) return;
      if (ev.target.tagName === "INPUT" && ev.target.type !== "range") return; // typing in the find box
      if (ev.key === "/") { $("find-input").focus(); ev.preventDefault(); return; }
      if (ev.key === "?") { $("help").showModal(); ev.preventDefault(); return; }
      var action = KEYS[ev.key];
      if (!action) return;
      if (ev.target === $("slider") && /^Arrow|^Home$|^End$/.test(ev.key)) return; // the slider moves itself
      ev.preventDefault();
      run(action);
    });

    document.querySelectorAll("[data-action]").forEach(function (b) {
      b.addEventListener("click", function () { run(b.dataset.action); });
    });

    $("slider").addEventListener("input", function (ev) { stop(); go(Number(ev.target.value)); });
    $("help-button").addEventListener("click", function () { $("help").showModal(); });
    window.addEventListener("resize", drawTimeline);
    // Links to "#<step>" in the same page (replaceState never fires this).
    window.addEventListener("hashchange", function () {
      var step = Number(location.hash.slice(1));
      if (step >= 1) { stop(); go(step - 1); }
    });

    function startAt() {
      var hash = Number(location.hash.slice(1));
      if (hash >= 1) return hash - 1;
      return errorAt >= 0 ? errorAt : 0;
    }

    // --- start ----------------------------------------------------------------

    renderMeta();
    renderTabs();
    renderError();
    $("slider").max = Math.max(0, model.size - 1);
    if (model.size === 0) {
      $("code").appendChild(el("p", { class: "missing" }, "Nothing was recorded: no step ran in the recorded files."));
      $("position").textContent = "0 steps";
    } else {
      go(startAt());
    }
  }
})();
