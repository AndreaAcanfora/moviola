# frozen_string_literal: true

require_relative "../moviola"

module Moviola
  # Records each test of a suite and keeps the recording of the ones that
  # fail, as HTML viewers in one directory. moviola/minitest and
  # moviola/rspec plug it into their framework; it knows nothing about
  # either of them.
  #
  #   Moviola.tests.dir = "log/moviola"     # default: tmp/moviola
  #   Moviola.tests.max_events = 20_000
  #
  # The environment can change the defaults without touching the code:
  # MOVIOLA=0 turns recording off, MOVIOLA_DIR picks the directory.
  class TestRecorder
    DEFAULT_DIR = File.join("tmp", "moviola")
    MAX_NAME = 100

    # Where the recordings of failed tests are written.
    attr_accessor :dir
    # Passed to Moviola::PathFilter, Recorder and Inspector for each test.
    attr_accessor :include, :exclude, :max_events, :max_inspect
    # Whether tests are recorded at all.
    attr_writer :enabled

    def initialize(env: ENV)
      @dir = env.fetch("MOVIOLA_DIR", "").then { |dir| dir.empty? ? DEFAULT_DIR : dir }
      @enabled = env["MOVIOLA"] != "0"
      @include = [Dir.pwd]
      @exclude = []
      @max_events = Recorder::DEFAULT_MAX_EVENTS
      @max_inspect = Inspector::DEFAULT_LIMIT
      @saved = []
      @lock = Mutex.new
    end

    def enabled?
      @enabled
    end

    # Paths of the recordings written so far, in the order they were saved.
    def saved
      @lock.synchronize { @saved.dup }
    end

    # Runs one test under the recorder. The block runs the test and returns
    # the exception it failed with, or nil if it passed (or was skipped):
    # frameworks catch the failures of their tests, so it is up to them to
    # say how the test went. Returns the path of the recording when the
    # test failed, nil otherwise.
    #
    # An exception that escapes the block (an Interrupt, say) is raised
    # again once the recorder is off, and nothing is saved.
    def record(name)
      unless enabled?
        yield
        return
      end

      failure = nil
      escaped = nil
      filter = PathFilter.new(include: include, exclude: exclude)
      trace = recorder(filter).record do
        failure = yield
      rescue Exception => e # rubocop:disable Lint/RescueException
        escaped = e
      end
      raise escaped if escaped
      return unless failure

      save(trace.with_error(ErrorInfo.from(failure, filter)), name)
    end

    # One line saying where the recordings went, or nil if no test failed.
    def summary
      paths = saved
      return if paths.empty?

      count = paths.size
      "moviola: recorded #{count} failed test#{"s" unless count == 1} in #{dir}/ " \
        "(open #{File.basename(paths.first)}#{" and the others" if count > 1} in a browser)"
    end

    private

    def recorder(filter)
      Recorder.new(filter: filter, inspector: Inspector.new(limit: max_inspect), max_events: max_events)
    end

    def save(trace, name)
      path = @lock.synchronize do
        path = unique_path(name)
        @saved << path
        path
      end
      HTML.write(trace, path, title: "#{name} — moviola")
    end

    # "Cart#test_total" => "tmp/moviola/Cart_test_total.html"; two tests
    # whose names look the same once cleaned get "-2", "-3"...
    def unique_path(name)
      base = name.to_s.gsub(/[^\w.-]+/, "_").gsub(/\A[_.]+|_+\z/, "")[0, MAX_NAME]
      base = "test" if base.empty?
      path = File.join(dir, "#{base}.html")
      (2..).each do |n|
        return path unless @saved.include?(path)

        path = File.join(dir, "#{base}-#{n}.html")
      end
    end
  end

  # The TestRecorder used by moviola/minitest and moviola/rspec.
  def self.tests
    @tests ||= TestRecorder.new
  end
end
