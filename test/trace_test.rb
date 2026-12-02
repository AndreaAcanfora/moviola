# frozen_string_literal: true

require "test_helper"
require_relative "fixtures/shop"

class TraceTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def recorded(items = ["apple"])
    Moviola.record { Shop.new("apple" => 3).total(items) }
  end

  def test_reads_the_source_of_every_recorded_file
    trace = recorded
    shop = File.expand_path("fixtures/shop.rb", __dir__)

    assert_includes trace.paths, shop
    assert_equal File.read(shop), trace.sources[shop]
  end

  def test_copies_change_only_how_the_recording_ended
    trace = recorded
    error = Moviola::ErrorInfo.new(klass: "Minitest::Assertion", message: "Expected 4", backtrace: [])

    failed = trace.with_error(error)
    assert_predicate failed, :failed?
    assert_nil failed.result
    assert_equal trace.events, failed.events

    finished = trace.without_result
    assert_nil finished.result
    refute_predicate finished, :failed?
    assert_equal trace.sources, finished.sources
  end

  def test_serializes_to_the_documented_format_with_relative_paths
    hash = recorded.to_h(root: ROOT)

    assert_equal "moviola/1", hash["format"]
    assert_equal "3", hash["result"]
    assert_includes hash["files"].map { |f| f["path"] }, "test/fixtures/shop.rb"
    refute_includes JSON.generate(hash), ROOT

    line = hash["events"].find { |e| e["type"] == "line" }
    assert_equal %w[depth file frame line locals type], line.keys.sort
  end

  def test_round_trips_through_json
    trace = recorded(%w[apple kiwi])
    copy = Moviola::Trace.parse(JSON.generate(trace.to_h(root: ROOT)))

    assert_equal trace.events.size, copy.events.size
    assert_equal trace.events.map { |e| [e.type, e.line, e.frame, e.depth, e.locals, e.value] },
                 copy.events.map { |e| [e.type, e.line, e.frame, e.depth, e.locals, e.value] }
    assert_equal trace.frames.map(&:label), copy.frames.map(&:label)
    assert_equal "KeyError", copy.error.klass
    assert_equal trace.started_at.to_i, copy.started_at.to_i
    assert_equal File.read(File.join(ROOT, "test/fixtures/shop.rb")), copy.sources["test/fixtures/shop.rb"]
    assert_equal "test/fixtures/shop.rb", copy.events.find { |e| e.type == :raise }.path
  end

  def test_rejects_unknown_formats
    error = assert_raises(Moviola::Error) { Moviola::Trace.from_h("format" => "moviola/9") }
    assert_match(/moviola\/9/, error.message)
  end

  def test_a_deleted_file_has_no_source
    trace = Moviola::Trace.new(
      events: [Moviola::Event.new(index: 0, type: :line, path: "/nope/gone.rb", line: 1, frame: 0, depth: 1,
                                  locals: {}, value: nil)],
      frames: [], result: nil, error: nil, truncated: false, started_at: Time.now, duration: 0.0
    )
    assert_nil trace.sources["/nope/gone.rb"]
  end
end
