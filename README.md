# moviola

**Record a Ruby program, or a failing test, then scrub through every line it ran, back and forth.**

A *moviola* is the machine film editors used to run footage forwards and backwards, frame
by frame, until they found the exact cut. moviola does that for Ruby code: it records every
line a block runs, with the local variables at that moment, the calls, the return values and
the exception that ended it, so you can step to the moment things went wrong instead of
sprinkling `puts` and running it again.

![The moviola viewer stopped at a KeyError, with the locals, the call stack and the timeline](docs/screenshot.png)

**[Try the demo](https://andreaacanfora.github.io/moviola/demo.html)**: the recording of
[examples/checkout.rb](examples/checkout.rb), a checkout that fails on a tax lookup. It opens at
the exception; press `←` and `↑` to walk back and find where the country code went wrong.

> **Status:** first version (0.1.0). The recorder, the trace format, the HTML viewer, the
> `moviola` command and the RSpec/Minitest integration are complete and tested on Ruby 3.2–3.4.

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

### From the command line

```sh
moviola run checkout.rb --coupon KIWI     # records the script, writes tmp/moviola/checkout.html
moviola checkout.rb                       # "run" is optional
moviola -e 'Checkout.new(cart).total' -r ./lib/checkout
moviola -o tmp/checkout.json checkout.rb  # JSON instead of HTML
```

The script runs as it would with `ruby checkout.rb ...`: same `ARGV`, `$0` and output. The
command prints where the recording went and exits with the script's status (1 if it raised).
Options go before the script (after `run`, if you use it); everything after the script
belongs to it.

| option              | meaning                                                          |
|---------------------|------------------------------------------------------------------|
| `-e CODE`           | record CODE instead of a script                                  |
| `-o`, `--out PATH`  | where to write; `.json` writes the trace, anything else the viewer (default `tmp/moviola/SCRIPT.html`) |
| `--include DIR`     | record files under DIR (repeatable; default: current directory)  |
| `--exclude DIR`     | skip files under DIR even inside `--include` (repeatable)        |
| `--max-events N`    | stop recording after N steps (default 100000)                    |
| `--max-inspect N`   | keep at most N characters of each value (default 200)            |
| `--title TEXT`      | title of the HTML page                                           |
| `-I DIR`, `-r LIB`  | like ruby's: load path and libraries required before recording   |
| `-q`, `--quiet`     | print nothing                                                    |

### From Ruby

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

### In your tests

Require the integration for your framework and every test is recorded; the ones that fail
are saved as viewers in `tmp/moviola/`, one file per test.

```ruby
# test/test_helper.rb
require "minitest/autorun"
require "moviola/minitest"
```

```ruby
# spec/spec_helper.rb (or run `rspec -r moviola/rspec`)
require "moviola/rspec"
```

```
4 runs, 2 assertions, 1 failures, 1 errors, 0 skips
moviola: recorded 2 failed tests in tmp/moviola/ (open CartTest_test_fails.html and the others in a browser)
```

The recording covers `setup`, the test and `teardown` (RSpec: hooks and the example) and ends
with the test's failure: the assertion that did not hold, or the exception it raised. Skipped
tests and RSpec examples marked `pending` are not saved. Recording makes tests slower, so you
may want it only when hunting a failure, or only in CI:

| setting                          | default        |                                         |
|----------------------------------|----------------|-----------------------------------------|
| `MOVIOLA=0`                      | on             | turn recording off                      |
| `MOVIOLA_DIR=log/rec`            | `tmp/moviola`  | where recordings go                     |
| `Moviola.tests.include = [...]`  | `[Dir.pwd]`    | same as `Moviola.record`'s options      |
| `Moviola.tests.exclude = [...]`  | `[]`           |                                         |
| `Moviola.tests.max_events = n`   | `100_000`      |                                         |
| `Moviola.tests.max_inspect = n`  | `200`          |                                         |

On CI, upload the directory when the tests fail and download the recordings from the run's
page. For GitHub Actions, add this step after the tests (a complete workflow is in
[examples/github-actions.yml](examples/github-actions.yml)):

```yaml
- name: Upload the recordings of failed tests
  if: failure()
  uses: actions/upload-artifact@v4
  with:
    name: moviola
    path: tmp/moviola/
    if-no-files-found: ignore
```

Files are overwritten, never deleted: clear `tmp/moviola/` yourself if old recordings get in
the way.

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
- **Step**: the kind of step, the method or block it ran in and its `self`.
- **Call stack**: click a frame to jump to where it was at that moment.
- **Timeline** of the call depth across the whole recording, with exceptions in red: click or
  drag to jump.
- **Find** when a variable took a value: type `total` (any new value) or `total = 42` (a value
  containing `42`) under the locals, Enter for the next time, Shift+Enter for the previous.
  Click a local to go back to the step where it took its current value, following it through
  blocks and method arguments to where it was assigned.
- The address bar follows the step (`checkout.html#42`), so a link can point at a moment.
- The recording is stored gzipped inside the page (a 15,000-step trace takes about 200 KB);
  `Moviola::HTML.render(trace, compress: false)` keeps it as plain JSON.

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
| `/`              | find when a variable took a value        |
| click a line no. | next time that line runs (`Shift`: previous) |

## Roadmap

- [x] Recorder: calls, lines, returns, raises, locals, frames
- [x] Versioned JSON trace format
- [x] Self-contained HTML viewer: timeline, step back/forward/over/out, locals diff
- [x] `moviola run script.rb` and `moviola -e` command
- [x] Find when a variable took a value
- [x] Record failing tests automatically in RSpec and Minitest, save them as CI artifacts
- [x] Demo page
- [ ] Publish the gem on RubyGems
- [ ] Record other threads and Ractors, on request

## Limits

- Only the thread that started the recording is recorded.
- Values are recorded with `#inspect`, cut at `max_inspect` characters: a recording shows
  what an object looked like, it cannot be poked at like a live debugger session.
- Local variables are recorded at every step; instance variables only through `self`,
  inspected once when the method or block starts (shown under the current step).
- Recording slows the program down a lot: point it at the code under suspicion, not at a
  whole application at full speed, and use `max_events` to keep it bounded.
- On Ruby 3.2, a method that rescues an exception and returns on the same line is shown
  without its return value (3.3 added the TracePoint event that tells).

## Development

```sh
bundle install
bundle exec rake test     # Ruby tests
rake viewer               # viewer tests, needs Node 18+
rake demo                 # re-record docs/demo.html from examples/checkout.rb
```

Requires Ruby 3.2 or newer.

## License

MIT
