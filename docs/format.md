# The `moviola/1` trace format

A recording is a single JSON object. `Moviola::Trace#to_h` produces it and
`Moviola::Trace.from_h` / `Moviola::Trace.parse` read it back.

```json
{
  "format": "moviola/1",
  "ruby": "ruby 3.4.7",
  "started_at": "2026-11-28T23:41:07.512Z",
  "duration": 0.000412,
  "truncated": false,
  "result": "8",
  "error": null,
  "files":  [{ "path": "lib/shop.rb", "source": "class Shop\n..." }],
  "frames": [{ "id": 0, "parent": null, "label": "Shop#total", "file": 0, "line": 10, "receiver": "#<Shop ...>" }],
  "events": [
    { "type": "call",   "file": 0, "line": 10, "frame": 0, "depth": 1, "locals": { "items": "[\"apple\"]", "sum": "nil" } },
    { "type": "line",   "file": 0, "line": 11, "frame": 0, "depth": 1, "locals": { "items": "[\"apple\"]", "sum": "nil" } },
    { "type": "return", "file": 0, "line": 16, "frame": 0, "depth": 1, "locals": { "items": "[\"apple\"]", "sum": "3" }, "value": "3" }
  ]
}
```

## Top level

| key          | type            | meaning                                                         |
|--------------|-----------------|-----------------------------------------------------------------|
| `format`     | string          | always `"moviola/1"` for this version                           |
| `ruby`       | string          | engine and version that made the recording                      |
| `started_at` | string          | ISO 8601 UTC timestamp, millisecond precision                   |
| `duration`   | number          | seconds the recorded block ran (with recording overhead)        |
| `truncated`  | boolean         | `true` if recording stopped at `max_events`                     |
| `result`     | string or null  | inspected return value of the block; `null` if it raised or has no value (scripts run by the `moviola` command) |
| `error`      | object or null  | `class`, `message`, `backtrace` (recorded files only)            |
| `files`      | array           | every recorded file: `path` and `source` (`null` if unreadable) |
| `frames`     | array           | method and block activations, indexed by `id`                   |
| `events`     | array           | the steps, in the order they ran                                |

Paths inside the project root are relative to it, so a shared recording does
not reveal where it was made.

## Frames

`label` is `Klass#method`, `Klass.method`, `block in Klass#method` or
`<main>`. `parent` is the id of the calling frame (only recorded frames
count: a gem in between is skipped). `receiver` is the inspected `self`.

## Events

| key      | present on       | meaning                                                         |
|----------|------------------|-----------------------------------------------------------------|
| `type`   | all              | `call`, `line`, `return` or `raise`                             |
| `file`   | all              | index into `files`                                              |
| `line`   | all              | 1-based line number                                             |
| `frame`  | all              | id of the frame the step belongs to                             |
| `depth`  | all              | recorded frames on the stack, 1 = outermost                     |
| `locals` | call, line, return | name → inspected value, *before* the line runs (for `return`: when leaving) |
| `value`  | return, raise    | inspected return value, or `"Class: message"` of the exception  |

All inspected values are strings truncated to `max_inspect` characters (an
ellipsis `…` marks the cut). Values whose `#inspect` raises are written as
`#<Klass (#inspect raised SomeError)>`.

## Inside the HTML viewer

`Moviola::HTML` stores the same document in
`<script id="moviola-trace" data-encoding="...">`: with `gzip+base64` (the
default) it is the gzipped JSON in base64, with `json` it is the JSON itself,
every `<` written as `\u003c`.
