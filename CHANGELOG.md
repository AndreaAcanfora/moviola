# Changelog

## 0.1.0 (unreleased)

First version.

- `Moviola.record { }` records every line a block runs in your project's files: calls,
  returns, exceptions and the local variables before each line, with safe, truncated
  `#inspect`.
- `moviola/1`, a versioned JSON trace format ([docs/format.md](docs/format.md)), with paths
  relative to the project.
- `Moviola::HTML.write`: one self-contained HTML viewer per recording, gzipped, offline, with
  step back/forward/over/out, a timeline, the call stack, locals with changes highlighted and
  "when did this variable take this value?".
- The `moviola` command: `moviola run script.rb`, `moviola -e CODE`, with `--include`,
  `--exclude`, `--max-events`, `--max-inspect`, `-o` (`.html` or `.json`).
- `moviola/minitest` and `moviola/rspec`: failed tests are saved as viewers in
  `tmp/moviola/`, ready to upload from CI ([examples/github-actions.yml](examples/github-actions.yml)).
