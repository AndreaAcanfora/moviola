# frozen_string_literal: true

require "test_helper"
require_relative "fixtures/shop"

class RecorderTest < Minitest::Test
  SHOP = File.expand_path("fixtures/shop.rb", __dir__)

  def shop
    Shop.new("apple" => 3, "pear" => 5)
  end

  def test_records_lines_with_locals_before_each_line_runs
    trace = Moviola.record { shop.total(%w[apple pear]) }

    assert_equal "8", trace.result
    sums = trace.events.select { |e| e.type == :line && e.path == SHOP && e.line == 13 }
                 .map { |e| e.locals["sum"] }
    assert_equal %w[0 3], sums
  end

  def test_records_calls_returns_and_frame_labels
    trace = Moviola.record { Shop.open("apple" => 1).total(["apple"]) }

    labels = trace.frames.map(&:label)
    assert_includes labels, "Shop.open"
    assert_includes labels, "Shop#initialize"
    assert_includes labels, "Shop#total"
    assert_includes labels, "block in Shop#total"
    assert_includes labels, "Shop#price"

    price_return = trace.events.find { |e| e.type == :return && frame(trace, e).label == "Shop#price" }
    assert_equal "1", price_return.value
    assert_equal({ "item" => "\"apple\"" }, price_return.locals)
  end

  def test_frames_nest_and_depth_follows_the_stack
    trace = Moviola.record { shop.total(["apple"]) }

    price = trace.frames.find { |f| f.label == "Shop#price" }
    block = trace.frames.fetch(price.parent)
    assert_equal "block in Shop#total", block.label
    assert_equal "Shop#total", trace.frames.fetch(block.parent).label

    trace.events.each do |event|
      assert_equal ancestry(trace, event.frame), event.depth, "depth of event #{event.index}"
    end
  end

  def test_captures_the_escaping_exception_and_the_raise_step
    trace = Moviola.record { shop.total(%w[apple kiwi]) }

    assert_predicate trace, :failed?
    assert_nil trace.result
    assert_equal "KeyError", trace.error.klass
    assert_match(/kiwi/, trace.error.message)
    assert(trace.error.backtrace.all? { |line| line.start_with?(__dir__) })

    raised = trace.events.find { |e| e.type == :raise }
    assert_equal SHOP, raised.path
    assert_equal 19, raised.line
    assert_match(/\AKeyError: key not found: "kiwi"/, raised.value)
  end

  def test_frames_left_by_an_exception_have_no_return_value
    store = shop
    trace = Moviola.record { store.total(%w[kiwi]) }

    returns = trace.events.select { |e| e.type == :return && e.path == SHOP }
    assert_equal ["Shop#price", "block in Shop#total", "Shop#total"], returns.map { |e| frame(trace, e).label }
    assert(returns.all? { |e| e.value.nil? })
  end

  def test_a_method_that_rescues_and_returns_at_once_keeps_its_return_value
    skip "needs the :rescue event (Ruby 3.3+)" unless Moviola::Recorder::EVENTS.include?(:rescue)

    trace = Moviola.record { shop.rescued_price("kiwi") }

    returned = trace.events.find { |e| e.type == :return && frame(trace, e).label == "Shop#rescued_price" }
    assert_equal "0", returned.value
  end

  def test_the_stack_unwinds_when_an_exception_is_rescued_higher_up
    trace = Moviola.record { shop.safe_total(%w[kiwi]) }

    assert_equal "-1", trace.result
    rescue_line = trace.events.find { |e| e.type == :line && e.path == SHOP && e.line == 31 }
    assert_equal "Shop#safe_total", frame(trace, rescue_line).label
    assert_equal 2, rescue_line.depth
  end

  def test_skips_files_outside_include
    trace = Moviola.record(include: [File.join(__dir__, "nowhere")]) { shop.total(["apple"]) }

    assert_empty trace.events
    assert_equal "3", trace.result
  end

  def test_exclude_wins_over_include
    trace = Moviola.record(exclude: [File.join(__dir__, "fixtures")]) { shop.total(["apple"]) }

    refute(trace.events.any? { |e| e.path == SHOP })
    refute_empty trace.events
  end

  def test_never_records_library_code
    trace = Moviola.record { require "set"; Set.new([1, 2]).to_a.sum }

    assert(trace.events.all? { |e| e.path.start_with?(__dir__) })
  end

  def test_stops_at_max_events
    trace = Moviola.record(max_events: 5) { shop.total(%w[apple pear apple pear]) }

    assert_equal 5, trace.events.size
    assert_predicate trace, :truncated?
    assert_equal "16", trace.result
  end

  def test_inspect_called_by_the_recorder_is_not_recorded
    noisy = Class.new do
      def inspect
        @calls = (@calls || 0) + 1
        "#<noisy>"
      end
    end
    trace = Moviola.record do
      value = noisy.new
      value.object_id
    end

    assert(trace.frames.none? { |f| f.label.end_with?("#inspect") })
    assert(trace.events.any? { |e| e.locals&.fetch("value", nil) == "#<noisy>" })
  end

  def test_other_threads_are_not_recorded
    other = nil
    trace = Moviola.record do
      other = Thread.new { shop.total(["pear"]) }.value
      shop.total(["apple"])
    end

    assert_equal 5, other
    assert_equal ["\"apple\""], trace.events.select { |e| e.type == :return && frame(trace, e).label == "Shop#price" }
                                                .map { |e| e.locals["item"] }
  end

  def test_records_twice_in_a_row
    first = Moviola.record { shop.total(["apple"]) }
    second = Moviola.record { shop.total(["pear"]) }

    assert_equal "3", first.result
    assert_equal "5", second.result
    shop_lines = ->(trace) { trace.events.select { |e| e.path == SHOP }.map { |e| [e.type, e.line] } }
    assert_equal shop_lines.call(first), shop_lines.call(second)
  end

  def test_records_code_given_as_a_string_with_its_source
    path = File.join(Dir.pwd, "-e")
    code = "x = 1\ny = x + 1\nraise ArgumentError, \"y is \#{y}\"\n"
    recorder = Moviola::Recorder.new(filter: Moviola::PathFilter.new(include: ["/nowhere"]),
                                     sources: { path => code })
    trace = recorder.record { eval(code, TOPLEVEL_BINDING.dup, path, 1) } # rubocop:disable Security/Eval

    assert_equal [1, 2, 3], trace.events.select { |e| e.type == :line }.map(&:line)
    assert_equal({ path => code }, trace.sources)
    assert_equal "y is 2", trace.error.message
    assert_match(/\A#{Regexp.escape(path)}:3:/, trace.error.backtrace.first)
    assert_equal "-e", trace.to_h["files"][0]["path"]
  end

  private

  def frame(trace, event)
    trace.frames.fetch(event.frame)
  end

  def ancestry(trace, id)
    depth = 0
    while id
      depth += 1
      id = trace.frames.fetch(id).parent
    end
    depth
  end
end
