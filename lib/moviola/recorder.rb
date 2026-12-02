# frozen_string_literal: true

module Moviola
  # Records the code run by a block with a TracePoint.
  #
  # Only the thread that started the recording is traced, and only files the
  # PathFilter accepts end up in the trace. Everything the recorder does to
  # look at values happens with its own hook disarmed, so user code called by
  # #inspect never shows up as recorded steps.
  class Recorder
    # :rescue (Ruby 3.3+) only tells that an exception stopped unwinding the
    # stack; on 3.2 the next line event does it, a bit later.
    EVENTS = %i[call b_call return b_return line raise].tap do |events|
      TracePoint.new(:rescue) {}
      events << :rescue
    rescue ArgumentError
      # Ruby 3.2: no :rescue event.
    end.freeze
    DEFAULT_MAX_EVENTS = 100_000

    # +sources+ maps absolute paths to source text for code that has no file
    # on disk, such as a string run with eval: those paths are always
    # recorded, and the trace shows the given text for them.
    def initialize(filter: PathFilter.new, inspector: Inspector.new, max_events: DEFAULT_MAX_EVENTS, sources: {})
      raise ArgumentError, "max_events must be positive" unless max_events.positive?

      @filter = filter
      @sources = sources.freeze
      @inspector = inspector
      @max_events = max_events
    end

    # Runs the block under the recorder and returns a Trace. Exceptions raised
    # by the block are captured in Trace#error instead of propagating.
    def record(&block)
      raise ArgumentError, "a block is required" unless block

      reset
      started_at = Time.now
      clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result, error = run(&block)
      duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - clock

      Trace.new(
        events: @events, frames: @frames, result: error ? nil : @inspector.call(result),
        error: error && ErrorInfo.from(error, @filter, @sources), truncated: @truncated,
        started_at: started_at, duration: duration, sources: @sources
      )
    end

    private

    def reset
      @events = []
      @frames = []
      @stack = []
      @truncated = false
      @busy = false
      @unwinding = false
      @thread = Thread.current
    end

    def run
      @tracepoint = TracePoint.new(*EVENTS) { |tp| handle(tp) }
      result = nil
      begin
        @tracepoint.enable(target_thread: @thread) { result = yield }
      rescue Exception => e # rubocop:disable Lint/RescueException
        return [nil, e]
      ensure
        @tracepoint.disable if @tracepoint.enabled?
      end
      [result, nil]
    end

    def handle(tp)
      return if @busy || !Thread.current.equal?(@thread)
      # Wherever it happens, a rescue ends the unwinding: frames returning
      # after it return a real value.
      return @unwinding = false if tp.event == :rescue
      return unless @sources.key?(tp.path) || @filter.record?(tp.path)

      @busy = true
      begin
        dispatch(tp)
      ensure
        @busy = false
      end
    end

    def dispatch(tp)
      case tp.event
      when :call, :b_call
        push_frame(tp)
        add(tp, :call, locals(tp))
      when :line
        current_frame(tp)
        @unwinding = false
        add(tp, :line, locals(tp))
      when :return, :b_return
        current_frame(tp)
        # A frame left by an exception has no return value to show.
        add(tp, :return, locals(tp), @unwinding ? nil : @inspector.call(tp.return_value))
        @stack.pop
      when :raise
        current_frame(tp)
        @unwinding = true
        add(tp, :raise, nil, describe(tp.raised_exception))
      end
    end

    def add(tp, type, locals, value = nil)
      if @events.size >= @max_events
        @truncated = true
        @tracepoint.disable
        return
      end

      @events << Event.new(
        index: @events.size, type: type, path: File.expand_path(tp.path), line: tp.lineno,
        frame: @stack.last, depth: @stack.size, locals: locals, value: value
      )
    end

    def push_frame(tp)
      frame = Frame.new(
        id: @frames.size, parent: @stack.last, label: label(tp), path: File.expand_path(tp.path),
        line: tp.lineno, receiver: @inspector.call(tp.self)
      )
      @frames << frame
      @stack << frame.id
    end

    # Steps can happen with no recorded frame on the stack: top-level code
    # of a required file, or a block whose b_call happened before recording
    # started. They get a synthetic frame so every event has one.
    def current_frame(tp)
      push_frame(tp) if @stack.empty?
    end

    def label(tp)
      method = tp.method_id
      owner = tp.defined_class
      name =
        if method.nil?
          "<main>"
        elsif owner&.singleton_class?
          "#{singleton_owner(tp, owner)}.#{method}"
        else
          "#{owner&.name || owner.inspect}##{method}"
        end
      tp.event == :b_call ? "block in #{name}" : name
    end

    def singleton_owner(tp, owner)
      receiver = tp.self
      return receiver.name if receiver.is_a?(Module) && receiver.name

      owner.inspect
    end

    def locals(tp)
      binding = tp.binding
      return {} unless binding

      binding.local_variables.to_h do |name|
        [name.to_s, @inspector.call(binding.local_variable_get(name))]
      end
    end

    def describe(exception)
      @inspector.text("#{exception.class}: #{exception.message}")
    rescue StandardError
      exception.class.to_s
    end
  end
end
