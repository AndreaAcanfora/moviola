# moviola

**Record a Ruby program, or a failing test, then scrub through every line it ran, back and forth.**

A *moviola* is the machine film editors used to run footage forwards and backwards, frame
by frame, until they found the exact cut. moviola does that for Ruby code: it records every
line a block runs, with the local variables at that moment, the calls, the return values and
the exception that ended it, so you can step to the moment things went wrong instead of
sprinkling `puts` and running it again.

> **Status:** early development. The recorder and the trace format work today; the
> self-contained HTML viewer, the `moviola` command and the RSpec/Minitest integration are
> next.

## Why

- **Zero dependencies.** Pure Ruby on top of `TracePoint`. Nothing to install but the gem.
- **Only your code.** The standard library, installed gems and moviola itself are never
  recorded, so a trace reads like your source, not like Rails internals.
- **Safe to point at anything.** Values are truncated, a broken `#inspect` becomes a
  placeholder, other threads are left alone, and a step limit keeps big programs in check.
- **Shareable.** A recording is one JSON document (soon: one HTML file) with paths relative
  to the project, ready to attach to a bug report or upload from CI.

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

## Roadmap

- [x] Recorder: calls, lines, returns, raises, locals, frames
- [x] Versioned JSON trace format
- [ ] Self-contained HTML viewer: timeline, step back/forward/over/out, locals diff
- [ ] `moviola run script.rb` command
- [ ] Record failing tests automatically in RSpec and Minitest, save them as CI artifacts

## Development

```sh
bundle install
bundle exec rake test
```

Requires Ruby 3.2 or newer.

## License

MIT
