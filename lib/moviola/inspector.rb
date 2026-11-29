# frozen_string_literal: true

module Moviola
  # Turns arbitrary Ruby values into short, safe strings.
  #
  # Recorded programs can hold huge collections, objects whose #inspect raises,
  # or objects that override #inspect with something slow. The inspector never
  # lets any of that escape into the recording: it truncates, and it reports
  # failures instead of raising them.
  class Inspector
    DEFAULT_LIMIT = 200
    ELLIPSIS = "…"

    attr_reader :limit

    def initialize(limit: DEFAULT_LIMIT)
      raise ArgumentError, "limit must be positive" unless limit.positive?

      @limit = limit
    end

    # The inspected value, truncated to the limit.
    def call(value)
      text(safe_inspect(value))
    end

    # A plain string, made valid UTF-8 and truncated to the limit.
    def text(string)
      string = string.to_s
      unless string.encoding == Encoding::UTF_8 && string.valid_encoding?
        string = string.dup.force_encoding(Encoding::UTF_8) if string.encoding == Encoding::BINARY
        string = string.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
        string = string.scrub
      end
      return string if string.length <= limit

      string[0, limit - ELLIPSIS.length] + ELLIPSIS
    end

    private

    def safe_inspect(value)
      string = value.inspect
      string.is_a?(String) ? string : fallback(value, "#inspect returned #{string.class}")
    rescue Exception => e # rubocop:disable Lint/RescueException
      # A broken #inspect (even one raising NotImplementedError or
      # SystemStackError) must not crash the program being recorded.
      fallback(value, "#inspect raised #{e.class}")
    end

    def fallback(value, reason)
      klass = Kernel.instance_method(:class).bind_call(value)
      "#<#{klass} (#{reason})>"
    rescue StandardError
      "#<? (#{reason})>"
    end
  end
end
