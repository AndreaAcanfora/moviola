# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "moviola/test_recorder"
require_relative "fixtures/shop"

class TestRecorderTest < Minitest::Test
  FIXTURES = File.expand_path("fixtures", __dir__)

  def setup
    @dir = Dir.mktmpdir
    @tests = Moviola::TestRecorder.new(env: {})
    @tests.dir = @dir
    @tests.include = [FIXTURES]
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  # Runs a fake test that fails the way a framework reports it: the
  # exception is caught and handed back, not raised.
  def failing_test
    Shop.new("apple" => 3).total(%w[apple kiwi])
    nil
  rescue KeyError => e
    e
  end

  def test_a_passing_test_saves_nothing
    ran = false
    assert_nil(@tests.record("Shop#test_ok") do
      ran = Shop.new("apple" => 3).total(%w[apple]) == 3
      nil
    end)
    assert ran
    assert_empty @tests.saved
    assert_empty Dir.children(@dir)
    assert_nil @tests.summary
  end

  def test_a_failing_test_is_saved_with_its_failure_and_steps
    path = @tests.record("ShopTest#test_total") { failing_test }

    assert_equal File.join(@dir, "ShopTest_test_total.html"), path
    assert_equal [path], @tests.saved
    html = File.read(path)
    assert_includes html, "<title>ShopTest#test_total — moviola</title>"
    data = recording_in_page(html)
    assert_equal "KeyError", data["error"]["class"]
    assert_match(/kiwi/, data["error"]["message"])
    assert(data["error"]["backtrace"].all? { |line| line.include?("fixtures/shop.rb") })
    assert_nil data["result"]
    assert_includes data["frames"].map { |f| f["label"] }, "Shop#price"
    assert_operator data["events"].size, :>, 5
  end

  def test_names_become_distinct_file_names
    paths = 3.times.map { @tests.record("a test: with / odd chars") { failing_test } }
    paths << @tests.record("???") { failing_test }

    assert_equal %w[a_test_with_odd_chars.html a_test_with_odd_chars-2.html a_test_with_odd_chars-3.html test.html],
                 paths.map { |path| File.basename(path) }
    assert_equal paths, @tests.saved
    assert_match "recorded 4 failed tests in #{@dir}/", @tests.summary
  end

  def test_an_exception_that_escapes_is_raised_again_and_not_saved
    assert_raises(Interrupt) { @tests.record("t") { raise Interrupt } }
    assert_empty @tests.saved
  end

  def test_disabled_runs_the_test_without_recording
    @tests.enabled = false
    ran = false
    assert_nil(@tests.record("t") do
      ran = true
      failing_test
    end)
    assert ran
    assert_empty Dir.children(@dir)
  end

  def test_the_environment_sets_the_defaults
    defaults = Moviola::TestRecorder.new(env: {})
    assert defaults.enabled?
    assert_equal "tmp/moviola", defaults.dir
    assert_equal "tmp/moviola", Moviola::TestRecorder.new(env: { "MOVIOLA_DIR" => "" }).dir

    custom = Moviola::TestRecorder.new(env: { "MOVIOLA" => "0", "MOVIOLA_DIR" => "log/rec" })
    refute custom.enabled?
    assert_equal "log/rec", custom.dir
  end

  def test_options_reach_the_recorder
    @tests.max_events = 3
    path = @tests.record("t") { failing_test }
    data = recording_in_page(File.read(path))
    assert data["truncated"]
    assert_equal 3, data["events"].size
  end

  def test_the_shared_instance
    assert_same Moviola.tests, Moviola.tests
  end
end
