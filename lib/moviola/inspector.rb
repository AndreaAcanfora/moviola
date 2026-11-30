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

    # Plain Arrays, Hashes and Strings are inspected piece by piece and the
    # work stops once the text is past the limit: a program that grows a
    # big collection would otherwise pay for inspecting all of it at every
    # step. The text is the same #inspect would give, up to the cut.
    def safe_inspect(value, budget = limit + 1, seen = {})
      klass = Kernel.instance_method(:class).bind_call(value)
      if klass == Array then bounded_array(value, budget, seen)
      elsif klass == Hash then bounded_hash(value, budget, seen)
      elsif klass == String && value.length > budget then value[0, budget].inspect
      else plain_inspect(value)
      end
    rescue Exception => e # rubocop:disable Lint/RescueException
      fallback(value, "#inspect raised #{e.class}")
    end

    def bounded_array(array, budget, seen)
      return "[...]" if seen.key?(array.__id__)

      seen[array.__id__] = true
      out = +"["
      array.each_with_index do |item, i|
        out << ", " if i.positive?
        out << safe_inspect(item, [budget - out.length, 0].max, seen)
        break if out.length > budget
      end
      out << "]"
    ensure
      seen.delete(array.__id__)
    end

    # Each key is written by Hash#inspect itself ({key => 0} minus "{" and
    # "0}"), so the "key => value" or "key: value" style of the running Ruby
    # is kept.
    def bounded_hash(hash, budget, seen)
      return "{...}" if seen.key?(hash.__id__)

      seen[hash.__id__] = true
      out = +"{"
      hash.each_with_index do |(key, value), i|
        out << ", " if i.positive?
        out << { key => 0 }.inspect.delete_prefix("{").delete_suffix("0}")
        out << safe_inspect(value, [budget - out.length, 0].max, seen)
        break if out.length > budget
      end
      out << "}"
    ensure
      seen.delete(hash.__id__)
    end

    def plain_inspect(value)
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
