# frozen_string_literal: true

require_relative "moviola/version"
require_relative "moviola/inspector"
require_relative "moviola/path_filter"
require_relative "moviola/event"
require_relative "moviola/trace"
require_relative "moviola/recorder"
require_relative "moviola/html"

# moviola records the execution of Ruby code, line by line, so it can be
# replayed back and forth after the fact.
module Moviola
  class Error < StandardError; end

  # Records every line the block runs and returns a Moviola::Trace.
  #
  #   trace = Moviola.record { checkout(cart) }
  #   trace.events.size   # => 412
  #   trace.error         # => #<Moviola::ErrorInfo klass="KeyError", ...>
  #
  # Options:
  #   include:     directories whose files are recorded (default: Dir.pwd)
  #   exclude:     directories to skip even inside +include+
  #   max_events:  stop recording after this many steps (default: 100_000)
  #   max_inspect: longest inspected value kept, in characters (default: 200)
  #
  # An exception raised by the block does not propagate: it ends up in
  # Trace#error, next to the steps that led to it.
  def self.record(include: [Dir.pwd], exclude: [], max_events: Recorder::DEFAULT_MAX_EVENTS,
                  max_inspect: Inspector::DEFAULT_LIMIT, &)
    recorder = Recorder.new(
      filter: PathFilter.new(include: include, exclude: exclude),
      inspector: Inspector.new(limit: max_inspect),
      max_events: max_events
    )
    recorder.record(&)
  end
end
