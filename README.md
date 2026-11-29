# moviola

**Record a Ruby program, or a failing test, then scrub through every line it ran, back and forth.**

A *moviola* is the machine film editors used to run footage forwards and backwards, frame
by frame, until they found the exact cut. moviola does that for Ruby code: it records every
line a block runs, with the local variables at that moment, the calls, the return values and
the exception that ended it, so you can step to the moment things went wrong instead of
sprinkling `puts` and running it again.

> **Status:** early development. The recorder, the trace format and the HTML viewer work
> today; the `moviola` command and the RSpec/Minitest integration are next.

## Why

- **Zero dependencies.** Pure Ruby on top of `TracePoint`. Nothing to install but the gem.
- **Only your code.** The standard library, installed gems and moviola itself are never
  recorded, so a trace reads like your source, not like Rails internals.
- **Safe to point at anything.** Values are truncated, a broken `#inspect` becomes a
  placeholder, other threads are left alone, and a step limit keeps big programs in check.
- **Shareable.** A recording is one self-contained HTML file (or one JSON document) with
  paths relative to the project, ready to attach to a bug report or upload from CI. It opens
  offline in any browser and loads nothing from the network.

## Usage

```ruby
require "moviola"

trace = Moviola.record { Checkout.new(cart).total }

trace.error.to_s       # => "KeyError: key not found: \"kiwi\""
trace.events.size      # => 23

raised = trace.events.find { |e| e.type == :raise }
raised.line                                # => 19
trace.events[raised.index - 1].locals      # => {"item"=>"\"kiwi\""}
trace.frames[raised.frame].label           # => "Checkout#price"

File.write("checkout.moviola.json", trace.to_json)
```

`Moviola.record` never raises what the block raises: the exception ends up in `trace.error`,
right after the steps that caused it.

| option        | default    | meaning                                         |
|---------------|------------|-------------------------------------------------|
| `include:`    | `[Dir.pwd]`| directories whose files are recorded            |
| `exclude:`    | `[]`       | directories skipped even inside `include`       |
| `max_events:` | `100_000`  | stop recording after this many steps            |
| `max_inspect:`| `200`      | longest inspected value kept, in characters     |

The JSON format is documented in [docs/format.md](docs/format.md).

## The viewer

```ruby
Moviola::HTML.write(trace, "tmp/checkout.html")   # => "tmp/checkout.html"
html = Moviola::HTML.render(trace, title: "Checkout with a kiwi")
```

Open the file in a browser. A failed recording starts at the line that raised; from there you
can walk backwards to see how the program got there.

- **Source** with the current line highlighted, the lines that ran marked in the gutter and the
  return value or exception shown next to the line that produced it.
- **Locals** before the line runs: new and changed values are highlighted, variables not
  assigned yet are dimmed.
- **Call stack**: click a frame to jump to where it was at that moment.
- **Timeline** of the call depth across the whole recording, with exceptions in red: click or
  drag to jump.
- The address bar follows the step (`checkout.html#42`), so a link can point at a moment.

| key              | action                                   |
|------------------|------------------------------------------|
| `→` / `L`        | next step                                |
| `←` / `H`        | previous step                            |
| `↓` / `N`        | step over calls                          |
| `↑` / `Shift+N`  | back over calls                          |
| `O`              | step out to the caller                   |
| `Shift+O`        | back to the line that made the call      |
| `E`              | go to the exception                      |
| `Home` / `End`   | first / last step                        |
| `Space`          | play / pause                             |
| click a line no. | next time that line runs (`Shift`: previous) |

## Roadmap

- [x] Recorder: calls, lines, returns, raises, locals, frames
- [x] Versioned JSON trace format
- [x] Self-contained HTML viewer: timeline, step back/forward/over/out, locals diff
- [ ] `moviola run script.rb` command
- [ ] Record failing tests automatically in RSpec and Minitest, save them as CI artifacts

## Development

```sh
bundle install
bundle exec rake test     # Ruby tests
rake viewer               # viewer tests, needs Node 18+
```

Requires Ruby 3.2 or newer.

## License

MIT
